import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airchat/core/crypto/device_identity.dart';
import 'package:airchat/core/crypto/peer_crypto_session.dart';
import 'package:airchat/core/logging/log.dart';
import 'package:airchat/core/storage/media_folders.dart';
import 'package:airchat/core/storage/storage_paths.dart';
import 'package:airchat/core/utils/file_names.dart';
import 'package:airchat/transport/base_connection_service.dart';
import 'package:airchat/transport/lan/discovery/mdns_discovery.dart';
import 'package:airchat/transport/lan/discovery/peer_directory.dart';
import 'package:airchat/transport/lan/discovery/udp_discovery.dart';
import 'package:airchat/transport/lan/files/chunk_cipher.dart';
import 'package:airchat/transport/lan/files/file_frames.dart';
import 'package:airchat/transport/lan/files/partial_store.dart';
import 'package:airchat/transport/lan/frame_codec.dart';
import 'package:airchat/transport/lan/lan_peer.dart';
import 'package:airchat/transport/peer_trust.dart';
import 'package:airchat/transport/transfer_progress.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

part 'file_transfer_v2.dart';

/// Peer discovery (UDP broadcast and mDNS) and encrypted messaging / file
/// transfer (TCP) on the local network.
///
/// See `docs/transport/overview.md` for the lifecycle and
/// `docs/transport/protocol.md` for the wire format.
///
/// The app creates one instance at startup and reaches it through
/// `ConnectionService`; tests create as many as they need.
class LanConnectionService implements BaseConnectionService {
  LanConnectionService();

  // ---------------------------------------------------------------------------
  // Configuration
  // ---------------------------------------------------------------------------

  static const int udpPort = 40401;
  static const int fileChunkSize = 64 * 1024;

  /// Files above this size are encrypted/decrypted on a background isolate.
  static const int isolateThreshold = 2 * 1024 * 1024;

  /// Minimum time between two progress events for the same transfer.
  static const Duration progressInterval = Duration(milliseconds: 100);

  /// Highest protocol version this build speaks. See
  /// `docs/transport/protocol.md`.
  static const int protocolVersion = 2;

  /// v2 connections send a ping this often and close if nothing arrives for
  /// [keepAliveTimeout], so a peer that vanished (Wi-Fi off, sleep) is
  /// noticed and queued messages wait for a reconnect.
  @visibleForTesting
  Duration keepAliveInterval = const Duration(seconds: 15);
  @visibleForTesting
  Duration keepAliveTimeout = const Duration(seconds: 45);

  /// Minimum time between automatic connection attempts to one peer.
  static const Duration reconnectInterval = Duration(seconds: 5);

  // ---------------------------------------------------------------------------
  // State
  // ---------------------------------------------------------------------------

  /// The app's files folder; received files go in its media folders
  /// (`MediaFolder`). Tests point this at a temporary directory.
  @visibleForTesting
  Future<String> Function() receivedFilesDir = getAirChatFilesDir;

  late String userId;
  late String name;
  late int tcpPort;

  /// This device's identity key. When set, the service speaks protocol v2
  /// with peers that support it; when null (tests), only v1.
  DeviceIdentity? identity;

  /// Remembers peers' identity keys and refuses changed keys.
  PeerTrust trust = MemoryPeerTrust();

  final UdpDiscovery _udp = UdpDiscovery(port: udpPort);
  final MdnsDiscovery _mdns = MdnsDiscovery();
  final PeerDirectory _directory = PeerDirectory();
  final List<StreamSubscription<Object>> _discoverySubs = [];
  StreamSubscription<Object>? _networkSub;
  Timer? _networkDebounce;
  bool _isDiscovering = false;
  ServerSocket? _serverSocket;

  /// Peers found by any discovery source or by a direct connection, one
  /// entry per device (connected or not).
  ValueNotifier<List<LanPeer>> get discoveredPeers => _directory.peers;

  @visibleForTesting
  PeerDirectory get directory => _directory;

  /// Called after each v2 file chunk is written, so tests can cut the
  /// connection at a known point.
  @visibleForTesting
  void Function(String fileId, int index)? debugOnChunkWritten;

  /// Awaited after a v2 chunk is decrypted, before it's saved, so tests can
  /// hold a chunk in flight.
  @visibleForTesting
  Future<void> Function(String fileId, int index)? debugBeforeChunkSave;

  /// Closes the connection to [peerId] as if the network dropped.
  @visibleForTesting
  void dropConnection(String peerId) => _established[peerId]?.socket.destroy();

  /// Connections whose handshake has completed, by peer userId.
  final Map<String, _PeerConnection> _established = {};

  /// Every open socket, including ones still handshaking.
  final Set<_PeerConnection> _all = {};

  /// Files being received with protocol v2, by peer and file id, across
  /// connections: a reconnect's new connection takes a file over from the
  /// old one (see `_onFileOffer`).
  final Map<String, _IncomingFileV2> _receivingV2 = {};

  /// IDs of peers with a ready, encrypted connection. Listen to this to show
  /// connection status in the UI.
  final ValueNotifier<Set<String>> connectedPeerIds = ValueNotifier(const {});

  final _messageController = StreamController<Map<String, dynamic>>.broadcast();
  final _fileController = StreamController<Map<String, dynamic>>.broadcast();
  final _progressController =
      StreamController<Map<String, dynamic>>.broadcast();
  final _receiptController = StreamController<Map<String, dynamic>>.broadcast();
  final _connectedController = StreamController<String>.broadcast();

  /// Peers we want a connection to (they have queued messages). The service
  /// connects whenever one of them is discovered.
  final Set<String> _wanted = {};
  final Set<String> _connecting = {};
  final Map<String, DateTime> _lastAttempt = {};

  /// Retries wanted peers at their last known address, for networks where
  /// discovery doesn't get through.
  Timer? _reconnectTimer;

  /// Delivery and read receipts from v2 peers:
  /// `{"from", "status": "delivered" | "read", "ids": [...]}`.
  Stream<Map<String, dynamic>> get receiptEventStream =>
      _receiptController.stream;

  /// Emits a peer's id each time a connection to it is established.
  Stream<String> get peerConnectedStream => _connectedController.stream;

  @override
  Stream<Map<String, dynamic>> get messageEventStream =>
      _messageController.stream;
  @override
  Stream<Map<String, dynamic>> get fileEventStream => _fileController.stream;
  @override
  Stream<Map<String, dynamic>> get fileTransferProgressStream =>
      _progressController.stream;

  List<LanPeer> get connectedPeers => _established.keys
      .map(
        (id) => discoveredPeers.value.firstWhere(
          (p) => p.userId == id,
          orElse: () => _established[id]!.asPeer(),
        ),
      )
      .toList();

  Set<String> get availablePeerIds =>
      discoveredPeers.value.map((p) => p.userId).toSet()
        ..removeAll(_established.keys);

  // ---------------------------------------------------------------------------
  // Discovery
  // ---------------------------------------------------------------------------

  /// Starts every discovery source (UDP broadcast and mDNS) and restarts
  /// them when the network changes. See `docs/transport/discovery.md`.
  Future<void> startDiscovery({
    required String userId,
    required String name,
    required int tcpPort,
  }) => _serial(() => _startDiscovery(userId, name, tcpPort));

  Future<void> stopDiscovery() => _serial(_stopDiscovery);

  /// Start and stop run one after another, so a quick stop-then-start (app
  /// resumed) can't interleave and leave a source half closed.
  Future<void> _discoveryOp = Future.value();
  Future<void> _serial(Future<void> Function() op) =>
      _discoveryOp = _discoveryOp.then((_) => op()).catchError((Object e) {
        log('Discovery start/stop failed: $e');
      });

  Future<void> _startDiscovery(String userId, String name, int tcpPort) async {
    if (_isDiscovering) return;
    this.userId = userId;
    this.name = name;
    this.tcpPort = tcpPort;
    _isDiscovering = true;
    final me = Announcement(userId: userId, name: name, tcpPort: tcpPort);

    _discoverySubs.addAll([
      for (final source in [_udp.sightings, _mdns.sightings])
        source.listen(_onSighting),
      for (final source in [_udp.departures, _mdns.departures])
        source.listen(_directory.remove),
    ]);
    try {
      await _udp.start(me);
    } catch (e) {
      log('UDP discovery unavailable: $e');
    }
    await _mdns.start(me);
    _watchNetwork();
    log('Started discovery');
  }

  Future<void> _stopDiscovery() async {
    if (!_isDiscovering) return;
    _isDiscovering = false;
    await _networkSub?.cancel();
    _networkSub = null;
    _networkDebounce?.cancel();
    for (final s in _discoverySubs) {
      await s.cancel();
    }
    _discoverySubs.clear();
    await _udp.stop();
    await _mdns.stop();
    _directory.clear();
    log('Stopped discovery');
  }

  void _onSighting(PeerSighting s) {
    _directory.add(s);
    _tryAutoConnect(s.userId);
  }

  /// On a network change (Wi-Fi joined or switched, hotspot on), interfaces
  /// and addresses change: re-read the broadcast targets and restart mDNS
  /// so it registers on the new network.
  void _watchNetwork() {
    try {
      String? previous;
      _networkSub = Connectivity().onConnectivityChanged.listen((results) {
        // The first event is the current state, not a change.
        final now = (results.map((r) => r.name).toList()..sort()).join(',');
        final changed = previous != null && previous != now;
        previous = now;
        if (!changed) return;
        _networkDebounce?.cancel();
        _networkDebounce = Timer(const Duration(seconds: 1), () {
          unawaited(
            _serial(() async {
              if (!_isDiscovering) return;
              log('Network changed; refreshing discovery');
              await _udp.refreshTargets();
              await _mdns.stop();
              await _mdns.start(
                Announcement(userId: userId, name: name, tcpPort: tcpPort),
              );
            }),
          );
        });
      }, onError: (Object e) => log('Network change events unavailable: $e'));
    } catch (e) {
      log('Network change events unavailable: $e');
    }
  }

  /// This device's IPv4 addresses, for "connect by address".
  Future<List<String>> localAddresses() => listLocalAddresses();

  // ---------------------------------------------------------------------------
  // Connections (TCP)
  // ---------------------------------------------------------------------------

  Future<void> startServer() async {
    if (_serverSocket != null) return;
    try {
      _serverSocket = await ServerSocket.bind(InternetAddress.anyIPv4, tcpPort);
      _serverSocket!.listen((s) => _run(_PeerConnection(s, isOutgoing: false)));
      log('TCP server listening on $tcpPort');
      unawaited(
        _partials()
            .then((s) => s.purgeOlderThan(_FileTransferV2.partialMaxAge))
            .catchError((Object e) => log('Purging partial files failed: $e')),
      );
    } catch (e) {
      log('Could not start TCP server on $tcpPort: $e');
    }
  }

  Future<void> stopServer() async {
    await _serverSocket?.close();
    _serverSocket = null;
    for (final c in _all.toList()) {
      c.socket.destroy();
    }
  }

  /// Marks [peerId] as wanted (or not). Wanted peers are connected to
  /// automatically whenever they are discovered or announce themselves.
  void setWanted(String peerId, {required bool wanted}) {
    if (wanted) {
      _wanted.add(peerId);
      _tryAutoConnect(peerId);
      _reconnectTimer ??= Timer.periodic(reconnectInterval, (_) {
        _wanted.forEach(_tryAutoConnect);
      });
    } else {
      _wanted.remove(peerId);
      if (_wanted.isEmpty) {
        _reconnectTimer?.cancel();
        _reconnectTimer = null;
      }
    }
  }

  /// Connects to a wanted peer at its current address, or the last address
  /// it was seen at, at most once per [reconnectInterval].
  void _tryAutoConnect(String peerId) {
    if (!_wanted.contains(peerId) ||
        _established.containsKey(peerId) ||
        _connecting.contains(peerId)) {
      return;
    }
    final now = DateTime.now();
    final last = _lastAttempt[peerId];
    if (last != null && now.difference(last) < reconnectInterval) return;
    final peer = _directory.find(peerId) ?? _directory.lastKnown(peerId);
    if (peer == null) return;
    _lastAttempt[peerId] = now;
    unawaited(connectToPeer(peer));
  }

  /// Connects to a device by address (the user typed it, or scanned it) and
  /// completes with its userId once the handshake is done.
  ///
  /// Throws if the device can't be reached, isn't AirChat, or is refused
  /// (e.g. its identity key changed).
  Future<String> connectToAddress(
    String host,
    int port, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final socket = await Socket.connect(host, port, timeout: timeout);
    final conn = _PeerConnection(socket, isOutgoing: true)
      ..announcedPort = port;
    unawaited(_run(conn));
    return conn.ready.future.timeout(
      timeout,
      onTimeout: () {
        socket.destroy();
        throw TimeoutException('No AirChat handshake from $host:$port');
      },
    );
  }

  /// Opens a connection to [peer] unless one is already established.
  Future<void> connectToPeer(LanPeer peer) async {
    if (_established.containsKey(peer.userId)) return;
    _connecting.add(peer.userId);
    try {
      // Ownership passes to _run, which destroys the socket on close.
      // ignore: close_sinks
      final socket = await Socket.connect(
        peer.ip,
        peer.port,
        timeout: const Duration(seconds: 5),
      );
      unawaited(
        _run(
          _PeerConnection(socket, isOutgoing: true)..announcedPort = peer.port,
        ),
      );
    } catch (e) {
      log('Could not connect to $peer: $e');
    } finally {
      _connecting.remove(peer.userId);
    }
  }

  /// Drives one connection from handshake to close.
  ///
  /// Frames are handled strictly one after another: `await for` pauses the
  /// socket while a frame is processed. v1.0 used an async `listen` callback,
  /// which let a file chunk be handled before its header had finished
  /// setting up, so the chunk was silently dropped.
  Future<void> _run(_PeerConnection conn) async {
    _all.add(conn);
    try {
      conn.socket.setOption(SocketOption.tcpNoDelay, true);
      conn.crypto = await PeerCryptoSession.create();
      final id = identity;
      conn.sendFrame(
        FrameType.connInit,
        utf8.encode(
          jsonEncode({
            'type': 'connection-init',
            'userId': userId,
            'connectionId': conn.connectionId,
            'timestamp': DateTime.now().millisecondsSinceEpoch,
            // v2 fields; 1.x peers ignore them.
            if (id != null) ...{
              'protocol': protocolVersion,
              'identityKey': id.publicKeyBase64,
              'name': name,
              'port': tcpPort,
            },
          }),
        ),
      );
      await for (final frame in const FrameDecoder().bind(conn.socket)) {
        final keepOpen = await _handleFrame(conn, frame);
        if (!keepOpen) break;
      }
    } catch (e) {
      log('Connection ${conn.peerId ?? conn.remoteAddress} failed: $e');
    } finally {
      await _close(conn);
    }
  }

  /// Returns false when the connection should be closed.
  Future<bool> _handleFrame(_PeerConnection conn, Frame frame) async {
    conn.lastReceived = DateTime.now();
    switch (frame.type) {
      case FrameType.connInit:
        // Only one CONN_INIT per connection: a second one could rebind the
        // connection to another userId and spoof the sender of later
        // messages.
        if (conn.peerId != null) return false;
        final map = _json(frame.payload);
        conn.peerId = map['userId'] as String;
        conn.peerName = map['name'] as String?;
        if (map['port'] case final int port when port > 0 && port <= 65535) {
          conn.announcedPort = port;
        }
        final id = identity;
        final peerProtocol = map['protocol'];
        final peerKey = map['identityKey'];
        final peerConnectionId = map['connectionId'];
        if (id != null &&
            peerProtocol is int &&
            peerProtocol >= 2 &&
            peerKey is String &&
            peerConnectionId is String) {
          // Protocol v2: sign our ephemeral key, bound to this connection.
          conn
            ..protocol = 2
            ..peerIdentityKey = base64Decode(peerKey)
            ..peerConnectionId = peerConnectionId;
          final eph = await conn.crypto!.publicKey;
          final sig = await id.sign(
            handshakeTranscript(eph, userId, peerConnectionId),
          );
          conn.sendFrame(
            FrameType.keyHandshake,
            utf8.encode(
              jsonEncode({'key': base64Encode(eph), 'sig': base64Encode(sig)}),
            ),
          );
        } else {
          conn.sendFrame(
            FrameType.keyHandshake,
            utf8.encode(await conn.crypto!.publicKeyBase64),
          );
        }

      case FrameType.keyHandshake:
        final peerId = conn.peerId;
        // Before CONN_INIT, or a second handshake: protocol violation.
        if (peerId == null || conn.crypto!.isEstablished) return false;
        final String peerEphemeral;
        if (conn.protocol >= 2) {
          final map = _json(frame.payload);
          peerEphemeral = map['key'] as String;
          final valid = await DeviceIdentity.verify(
            handshakeTranscript(
              base64Decode(peerEphemeral),
              peerId,
              conn.connectionId,
            ),
            signature: base64Decode(map['sig'] as String),
            publicKey: conn.peerIdentityKey!,
          );
          if (!valid) {
            log('Refusing $peerId: bad handshake signature');
            return false;
          }
        } else {
          peerEphemeral = utf8.decode(frame.payload);
        }
        final trusted = await trust.check(
          peerId,
          identityKey: conn.protocol >= 2 ? conn.peerIdentityKey : null,
          displayName: conn.peerName ?? _discoveredName(peerId),
        );
        if (!trusted) return false;
        await conn.crypto!.establish(peerEphemeral, protocol: conn.protocol);
        if (conn.protocol < 2) return _register(conn);
        // v2: we accept the peer; tell it, and wait for it to accept us.
        final proof = await conn.crypto!.seal(utf8.encode(_readyText));
        conn.sendFrame(FrameType.ready, utf8.encode(jsonEncode(proof)));

      case FrameType.ready:
        // Only after our own KEY_HANDSHAKE processing, once, and v2 only.
        if (conn.protocol < 2 ||
            !(conn.crypto?.isEstablished ?? false) ||
            conn.registered) {
          return false;
        }
        final plain = await conn.crypto!.open(_json(frame.payload));
        if (utf8.decode(plain) != _readyText) return false;
        final registered = _register(conn);
        if (registered) _startKeepAlive(conn);
        return registered;

      case FrameType.ping:
        if (conn.protocol >= 2) conn.sendFrame(FrameType.pong, const []);

      case FrameType.pong:
        break; // lastReceived is already updated

      case FrameType.chatMessage:
        if (!conn.registered) return false; // before the handshake finished
        final plain = await conn.crypto!.open(_json(frame.payload));
        // `from` is taken from the authenticated connection, not from the
        // payload, so a peer cannot post messages under another id.
        final message = (jsonDecode(utf8.decode(plain)) as Map<String, dynamic>)
          ..['from'] = conn.peerId;
        if (message['type'] == 'receipt') {
          if (conn.protocol >= 2) _receiptController.add(message);
        } else {
          _messageController.add(message);
        }

      case FrameType.fileOffer:
        if (!conn.registered || conn.protocol < 2) return false;
        return _onFileOffer(conn, frame.payload);

      case FrameType.fileAccept:
        if (!conn.registered || conn.protocol < 2) return false;
        return _onFileAccept(conn, frame.payload);

      case FrameType.fileChunk:
        if (!conn.registered || conn.protocol < 2) return false;
        return _onFileChunk(conn, frame.payload);

      case FrameType.fileCancel:
        if (!conn.registered || conn.protocol < 2) return false;
        return _onFileCancel(conn, frame.payload);

      case FrameType.fileHeader:
        if (!conn.registered) return false;
        await conn.incoming?.abort();
        conn.incoming = await _IncomingFile.start(
          _json(frame.payload),
          await receivedFilesDir(),
        );
        final header = Map<String, dynamic>.of(conn.incoming!.header)
          ..['from'] = conn.peerId
          ..['filePath'] = conn.incoming!.outFile.path
          ..['fileName'] = p.basename(conn.incoming!.outFile.path);
        _fileController.add(header);

      case FrameType.fileData:
        final incoming = conn.incoming;
        if (incoming == null) return true;
        incoming.add(frame.payload);
        _emitProgress(
          incoming.progressKey,
          incoming.id,
          incoming.received / incoming.size,
          TransferStatus.inProgress,
        );

      case FrameType.fileEnd:
        final incoming = conn.incoming;
        conn.incoming = null;
        if (incoming == null) return true;
        final ok = await incoming.finish(conn.crypto!);
        _emitProgress(
          incoming.progressKey,
          incoming.id,
          ok ? 1.0 : null,
          ok ? TransferStatus.success : TransferStatus.failed,
          force: true,
        );

      default:
        log('Ignoring unknown frame type ${frame.type}');
    }
    return true;
  }

  /// Makes [conn] the active connection for its peer once the handshake is
  /// done. Returns false if [conn] lost a duplicate-connection tie-break.
  ///
  /// When both devices connect to each other at the same moment there are two
  /// sockets. Both sides keep the connection opened by the device with the
  /// smaller userId, so they always agree. (v1.0 could close both.)
  bool _register(_PeerConnection conn) {
    final peerId = conn.peerId!;
    final existing = _established[peerId];
    if (existing != null && existing != conn) {
      final preferredInitiator = userId.compareTo(peerId) < 0 ? userId : peerId;
      final initiator = conn.isOutgoing ? userId : peerId;
      if (initiator != preferredInitiator) return false;
      existing.socket.destroy();
    }
    _established[peerId] = conn;
    conn.registered = true;
    connectedPeerIds.value = Set.unmodifiable(_established.keys);
    _rememberAddress(conn);
    if (!conn.ready.isCompleted) conn.ready.complete(peerId);
    _connectedController.add(peerId);
    log('Secure connection established with $peerId (v${conn.protocol})');
    return true;
  }

  void _startKeepAlive(_PeerConnection conn) {
    conn.keepAlive = Timer.periodic(keepAliveInterval, (_) {
      if (DateTime.now().difference(conn.lastReceived) > keepAliveTimeout) {
        log('No response from ${conn.peerId}; closing connection');
        conn.socket.destroy();
        return;
      }
      try {
        conn.sendFrame(FrameType.ping, const []);
      } catch (e) {
        log('Ping to ${conn.peerId} failed: $e');
      }
    });
  }

  /// Lists a directly connected peer (typed address, or it connected to
  /// us), so it shows up and can be reconnected to even if discovery
  /// never finds it.
  void _rememberAddress(_PeerConnection conn) {
    final port = conn.announcedPort;
    if (port == null) return; // incoming v1: its server port is unknown
    final peerId = conn.peerId!;
    final known = _directory.find(peerId);
    _directory.add(
      PeerSighting(
        userId: peerId,
        name: conn.peerName ?? known?.name ?? conn.remoteAddress,
        host: known?.ip ?? conn.remoteAddress,
        port: known?.port ?? port,
        source: SightingSource.direct,
      ),
    );
  }

  String? _discoveredName(String peerId) =>
      discoveredPeers.value.where((p) => p.userId == peerId).firstOrNull?.name;

  /// The protocol version of the connection to [peerId], or null if not
  /// connected.
  int? protocolOf(String peerId) => _established[peerId]?.protocol;

  /// Sends a delivery or read receipt. Does nothing unless the peer is
  /// connected and speaks v2.
  Future<void> sendReceipt(
    String peerId,
    String status,
    List<String> ids,
  ) async {
    final conn = _established[peerId];
    if (conn == null || conn.protocol < 2 || ids.isEmpty) return;
    await _sendOn(conn, {
      'type': 'receipt',
      'from': userId,
      'status': status,
      'ids': ids,
    });
  }

  /// Sends a reaction, edit or deletion (protocol 4.7). Throws a
  /// [StateError] unless the peer is connected and speaks v2: a v1 peer
  /// would show the action as a text message.
  Future<void> sendAction(String peerId, Map<String, dynamic> action) async {
    final conn = _established[peerId];
    if (conn == null) throw StateError('Not connected to $peerId');
    if (conn.protocol < 2) {
      throw StateError('$peerId speaks protocol v${conn.protocol}');
    }
    await _sendOn(conn, {...action, 'from': userId});
  }

  /// Stops sending or receiving file [id] with [peerId] and deletes what
  /// was received of it. Works whether or not the peer is connected: a
  /// paused incoming file loses its partial data so it can't resume.
  ///
  /// A v2 peer is told with FILE_CANCEL; a v1 peer is not (v1 has no such
  /// frame), the transfer just stops on this side.
  Future<void> cancelFile(String peerId, String id) async {
    final conn = _established[peerId];
    if (conn != null) {
      conn.canceledOut.add(id);
      final waiting = conn.pendingAccepts[id];
      if (waiting != null && !waiting.isCompleted) {
        waiting.completeError(TransferCanceled(id));
      }
      final incoming = _receivingV2[_receivingKey(peerId, id)];
      if (incoming != null) {
        await _failIncoming(
          incoming,
          notifySender: true,
          status: TransferStatus.canceled,
        );
      }
    }
    final store = await _partials();
    final partial = await store.find(peerId, id);
    if (partial != null && !partial.done) await store.delete(partial);
  }

  Future<void> _close(_PeerConnection conn) async {
    _all.remove(conn);
    if (!conn.ready.isCompleted) {
      conn.ready.completeError(
        StateError(
          'Connection to ${conn.remoteAddress} closed during handshake',
        ),
      );
      // Nobody may be listening (auto-connect); don't report it as unhandled.
      unawaited(conn.ready.future.catchError((Object _) => ''));
    }
    conn.keepAlive?.cancel();
    await conn.incoming?.abort();
    for (final incoming in conn.incomingV2.values.toList()) {
      await _pauseIncoming(incoming);
    }
    for (final waiting in conn.pendingAccepts.values) {
      if (!waiting.isCompleted) {
        waiting.completeError(const TransferInterrupted('connection closed'));
      }
    }
    await conn.closeCipherWorker();
    final peerId = conn.peerId;
    if (peerId != null && _established[peerId] == conn) {
      _established.remove(peerId);
      // A direct entry stays only while connected; then it ages out like
      // any other sighting unless discovery keeps seeing the peer.
      _directory.expireDirect(peerId);
      connectedPeerIds.value = Set.unmodifiable(_established.keys);
    }
    conn.socket.destroy();
  }

  // ---------------------------------------------------------------------------
  // Sending
  // ---------------------------------------------------------------------------

  _PeerConnection _connectionFor(LanPeer peer) =>
      _established[peer.userId] ??
      (throw StateError('Not connected to ${peer.name}'));

  Future<void> _sendMessageInternal(
    LanPeer peer,
    Map<String, dynamic> message,
  ) => _sendOn(_connectionFor(peer), message);

  Future<void> _sendOn(
    _PeerConnection conn,
    Map<String, dynamic> message,
  ) async {
    final enc = await conn.crypto!.seal(utf8.encode(jsonEncode(message)));
    conn.sendFrame(FrameType.chatMessage, utf8.encode(jsonEncode(enc)));
  }

  /// Sends one file. Transfers to the same peer are queued, because the
  /// protocol allows only one file in flight per connection.
  Future<void> _sendFileInternal(
    String id,
    LanPeer peer,
    String filePath, {
    String? fileName,
    String? fileType,
    String? caption,
  }) {
    final conn = _connectionFor(peer);
    // A retry of a file cancelled earlier.
    conn.canceledOut.remove(id);
    final result = conn.fileQueue.then(
      (_) => _transmitFile(
        conn,
        id,
        filePath,
        fileName: fileName,
        fileType: fileType,
        caption: caption,
      ),
    );
    // Keep the queue going even if this transfer fails.
    conn.fileQueue = result.catchError((_) {});
    return result;
  }

  Future<void> _transmitFile(
    _PeerConnection conn,
    String id,
    String filePath, {
    String? fileName,
    String? fileType,
    String? caption,
  }) async {
    if (conn.protocol >= 2) {
      return _transmitFileV2(
        conn,
        id,
        filePath,
        fileName: fileName,
        fileType: fileType ?? fileKindFromPath(filePath).wireName,
        caption: caption,
      );
    }
    final key = '${conn.hashCode}:out:$id';
    try {
      final file = File(filePath);
      if (!await file.exists()) {
        throw FileSystemException('File not found', filePath);
      }

      // v1 wire format: the whole file in one AES-GCM message. v2 peers use
      // chunked streaming instead (file_transfer_v2.dart).
      final plain = await file.readAsBytes();
      final enc = await conn.crypto!.encrypt(
        plain,
        inIsolate: plain.length > isolateThreshold,
      );
      final cipher = enc.cipherText is Uint8List
          ? enc.cipherText as Uint8List
          : Uint8List.fromList(enc.cipherText);

      conn.sendFrame(
        FrameType.fileHeader,
        utf8.encode(
          jsonEncode({
            'type': 'file',
            'from': userId,
            'name': name,
            'fileName': fileName ?? p.basename(filePath),
            'fileSize': cipher.length,
            'nonce': enc.nonce,
            'mac': enc.mac,
            // v1 knows image, video, audio and file only: a sticker is a
            // photo there.
            'fileType': fileKindFromPath(filePath).wireName,
            // The message id, so both sides store the file under the same id.
            // v1.0 sent the current time here; receivers treat it as opaque.
            'timestamp': id,
          }),
        ),
      );

      for (var offset = 0; offset < cipher.length; offset += fileChunkSize) {
        if (!_all.contains(conn)) throw StateError('Connection closed');
        if (conn.canceledOut.remove(id)) throw TransferCanceled(id);
        final end = (offset + fileChunkSize).clamp(0, cipher.length);
        conn.sendFrame(
          FrameType.fileData,
          Uint8List.sublistView(cipher, offset, end),
        );
        // Wait for the OS to accept the data so we don't queue the whole file
        // in memory and so progress reflects what was actually sent.
        await conn.socket.flush();
        _emitProgress(key, id, end / cipher.length, TransferStatus.inProgress);
      }
      conn.sendFrame(FrameType.fileEnd, const []);
      await conn.socket.flush();
      _emitProgress(key, id, 1.0, TransferStatus.success, force: true);
    } on TransferCanceled {
      _emitProgress(key, id, null, TransferStatus.canceled, force: true);
      rethrow;
    } catch (e) {
      log('Sending $filePath failed: $e');
      _emitProgress(key, id, null, TransferStatus.failed, force: true);
      rethrow;
    }
  }

  final Map<String, DateTime> _lastProgress = {};

  /// Emits a progress event, at most once per [progressInterval] per
  /// transfer unless [force] is set (used for the final event).
  void _emitProgress(
    String key,
    String id,
    double? progress,
    int status, {
    bool force = false,
    Map<String, Object?>? extra,
  }) {
    final now = DateTime.now();
    final last = _lastProgress[key];
    if (!force && last != null && now.difference(last) < progressInterval) {
      return;
    }
    if (force) {
      _lastProgress.remove(key);
    } else {
      _lastProgress[key] = now;
    }
    _progressController.add({
      'id': id,
      'progress': progress,
      'status': status,
      ...?extra,
    });
  }

  // ---------------------------------------------------------------------------
  // BaseConnectionService
  // ---------------------------------------------------------------------------

  @override
  Future<void> startService({
    required String userId,
    required String name,
    required int tcpPort,
  }) => startDiscovery(userId: userId, name: name, tcpPort: tcpPort);

  @override
  void stopService() => unawaited(stopDiscovery());

  @override
  Stream<List<dynamic>> get discoveredPeersStream {
    late final StreamController<List<LanPeer>> controller;
    void listener() => controller.add(discoveredPeers.value);
    controller = StreamController<List<LanPeer>>.broadcast(
      onListen: () {
        controller.add(discoveredPeers.value);
        discoveredPeers.addListener(listener);
      },
      onCancel: () {
        discoveredPeers.removeListener(listener);
        unawaited(controller.close());
      },
    );
    return controller.stream;
  }

  @override
  Future<void> sendMessage(
    String id,
    dynamic peer,
    String message,
    String? type, {
    Map<String, dynamic>? extra,
  }) {
    if (peer is! LanPeer) {
      throw ArgumentError.value(peer, 'peer', 'Not a LanPeer');
    }
    return _sendMessageInternal(peer, {
      ...?extra,
      'type': type ?? 'message',
      'from': userId,
      'name': name,
      'message': message,
      'timestamp': id,
    });
  }

  @override
  Future<void> sendFile(
    String id,
    dynamic peer,
    String filePath, {
    String? fileName,
    String? fileType,
    String? caption,
  }) {
    if (peer is! LanPeer) {
      throw ArgumentError.value(peer, 'peer', 'Not a LanPeer');
    }
    return _sendFileInternal(
      id,
      peer,
      filePath,
      fileName: fileName,
      fileType: fileType,
      caption: caption,
    );
  }

  static Map<String, dynamic> _json(Uint8List bytes) =>
      jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
}

/// One TCP connection and its per-connection state.
class _PeerConnection {
  _PeerConnection(this.socket, {required this.isOutgoing})
    : remoteAddress = socket.remoteAddress.address,
      remotePort = socket.remotePort {
    // Write errors (EPIPE, ECONNRESET when the peer drops us mid-write)
    // surface only on `done`. The read loop in _run already sees the close
    // and cleans up; without this the error escapes as an uncaught one.
    // Windows rarely reports them, Linux and Android do.
    socket.done.catchError((Object _) {});
  }

  final Socket socket;
  final bool isOutgoing;
  final String remoteAddress;
  final int remotePort;

  /// Sent in our CONN_INIT; the peer signs it (v2) to prove freshness.
  final String connectionId = const Uuid().v4();

  String? peerId;
  String? peerName;
  PeerCryptoSession? crypto;

  /// The port the peer's server listens on: the one we dialled, or the one
  /// it announced in CONN_INIT (v2). Null for an incoming v1 connection.
  int? announcedPort;

  /// Set once this connection is the active one for its peer.
  bool registered = false;

  /// Completes with the peer's id when the handshake is done, or with an
  /// error if the connection closes first.
  final Completer<String> ready = Completer<String>();

  /// 1 until both sides announce v2 in CONN_INIT.
  int protocol = 1;
  List<int>? peerIdentityKey;
  String? peerConnectionId;
  DateTime lastReceived = DateTime.now();
  Timer? keepAlive;
  _IncomingFile? incoming;
  Future<void> fileQueue = Future.value();

  /// v2 transfers: outgoing files waiting for the receiver's FILE_ACCEPT
  /// (first the resume offset, then the confirmation), by file id; and
  /// files being received.
  final Map<String, Completer<_Accept>> pendingAccepts = {};
  final Map<String, _IncomingFileV2> incomingV2 = {};

  /// Outgoing files the user cancelled; checked before and while sending.
  final Set<String> canceledOut = {};

  Future<ChunkCipherWorker>? _cipherWorker;

  /// The isolate that seals and opens file chunks, started on first use.
  Future<ChunkCipherWorker> cipherWorker() => _cipherWorker ??= () async {
    return ChunkCipherWorker.start(await crypto!.exportKeyBytes());
  }();

  Future<void> closeCipherWorker() async {
    final worker = _cipherWorker;
    _cipherWorker = null;
    if (worker == null) return;
    try {
      (await worker).close();
    } catch (e) {
      log('Closing chunk worker failed: $e');
    }
  }

  void sendFrame(int type, List<int> payload) =>
      socket.add(encodeFrame(type, payload));

  LanPeer asPeer() => LanPeer(
    userId: peerId!,
    name: peerName ?? peerId!,
    ip: remoteAddress,
    port: announcedPort ?? remotePort,
  );
}

/// A file being received: header data, temp file and output path.
class _IncomingFile {
  _IncomingFile._(this.header, this.tempFile, this.sink, this.outFile);

  final Map<String, dynamic> header;
  final File tempFile;
  final IOSink sink;
  final File outFile;
  int received = 0;

  String get id => header['timestamp'] as String;
  int get size => header['fileSize'] as int;
  String get progressKey => 'in:${tempFile.path}';

  /// Validates the header and prepares a temp file and a unique, sanitized
  /// output path inside the media folder for its kind.
  static Future<_IncomingFile> start(
    Map<String, dynamic> header,
    String baseDir,
  ) async {
    if (header['fileSize'] is! int || header['timestamp'] is! String) {
      throw const FormatException('Invalid file header');
    }
    final fileName = header['fileName'] as String? ?? 'file';
    final type = header['fileType'];
    final outDir = Directory(
      p.join(
        baseDir,
        MediaFolder.of(
          type is String ? type : 'file',
          fileName: fileName,
        ).path(),
      ),
    );
    await outDir.create(recursive: true);
    // The sender chooses fileName, so it is untrusted: sanitizing keeps the
    // output inside outDir (v1.0 allowed `../` path traversal).
    final outPath = await uniqueFilePath(outDir.path, fileName);
    final temp = File(
      p.join(Directory.systemTemp.path, 'airchat_${const Uuid().v4()}.part'),
    );
    // The sink is closed by finish() or abort().
    // ignore: close_sinks
    final sink = temp.openWrite();
    return _IncomingFile._(header, temp, sink, File(outPath));
  }

  void add(Uint8List chunk) {
    sink.add(chunk);
    received += chunk.length;
  }

  /// Decrypts the received data into [outFile]. Returns false on failure.
  Future<bool> finish(PeerCryptoSession crypto) async {
    try {
      await sink.close();
      if (received != size) {
        throw StateError('Expected $size bytes, received $received');
      }
      final cipher = await tempFile.readAsBytes();
      final plain = await crypto.decrypt(
        nonce: header['nonce'] as String,
        cipherText: cipher,
        mac: header['mac'] as String,
        inIsolate: cipher.length > LanConnectionService.isolateThreshold,
      );
      await outFile.writeAsBytes(plain, flush: true);
      return true;
    } catch (e) {
      log('Receiving ${outFile.path} failed: $e');
      return false;
    } finally {
      await _deleteTemp();
    }
  }

  Future<void> abort() async {
    try {
      await sink.close();
    } catch (_) {}
    await _deleteTemp();
  }

  Future<void> _deleteTemp() async {
    try {
      if (await tempFile.exists()) await tempFile.delete();
    } catch (_) {}
  }
}

/// The bytes a device signs in a v2 handshake: its ephemeral X25519 key, its
/// own userId and the connectionId the other side sent in CONN_INIT. The
/// connectionId is fresh for every connection, so a recorded signature
/// cannot be replayed.
/// Plaintext of the v2 READY frame. Decrypting it proves the peer derived
/// the same key.
const String _readyText = 'airchat-v2-ready';

@visibleForTesting
List<int> handshakeTranscript(
  List<int> ephemeralKey,
  String signerUserId,
  String receiverConnectionId,
) => [
  ...utf8.encode('airchat-v2-handshake'),
  0,
  ...ephemeralKey,
  ...utf8.encode(signerUserId),
  0,
  ...utf8.encode(receiverConnectionId),
];
