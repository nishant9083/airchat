import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';

import 'package:airchat/core/crypto/peer_crypto_session.dart';
import 'package:airchat/core/storage/storage_paths.dart';
import 'package:airchat/core/utils/file_names.dart';
import 'package:airchat/transport/base_connection_service.dart';
import 'package:airchat/transport/lan/frame_codec.dart';
import 'package:airchat/transport/lan/lan_peer.dart';
import 'package:airchat/transport/transfer_progress.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

/// Peer discovery (UDP broadcast) and encrypted messaging / file transfer
/// (TCP) on the local network.
///
/// See `docs/transport/overview.md` for the lifecycle and
/// `docs/transport/protocol.md` for the wire format.
class LanConnectionService implements BaseConnectionService {
  factory LanConnectionService() => _instance;
  LanConnectionService._internal();
  static final LanConnectionService _instance =
      LanConnectionService._internal();

  // ---------------------------------------------------------------------------
  // Configuration
  // ---------------------------------------------------------------------------

  static const int udpPort = 40401;
  static const Duration broadcastInterval = Duration(seconds: 2);
  static const int fileChunkSize = 64 * 1024;

  /// Files above this size are encrypted/decrypted on a background isolate.
  static const int isolateThreshold = 2 * 1024 * 1024;

  /// Minimum time between two progress events for the same transfer.
  static const Duration progressInterval = Duration(milliseconds: 100);

  // ---------------------------------------------------------------------------
  // State
  // ---------------------------------------------------------------------------

  /// Resolves the folder received files are saved under. Tests point this
  /// at a temporary directory.
  @visibleForTesting
  Future<String> Function() receivedFilesDir = getReceivedFilesDir;

  late String userId;
  late String name;
  late int tcpPort;

  RawDatagramSocket? _udpSocket;
  Timer? _broadcastTimer;
  bool _isDiscovering = false;
  ServerSocket? _serverSocket;

  /// Peers seen through discovery (connected or not).
  final ValueNotifier<List<LanPeer>> discoveredPeers = ValueNotifier([]);

  /// Connections whose handshake has completed, by peer userId.
  final Map<String, _PeerConnection> _established = {};

  /// Every open socket, including ones still handshaking.
  final Set<_PeerConnection> _all = {};

  /// IDs of peers with a ready, encrypted connection. Listen to this to show
  /// connection status in the UI.
  final ValueNotifier<Set<String>> connectedPeerIds = ValueNotifier(const {});

  final _messageController = StreamController<Map<String, dynamic>>.broadcast();
  final _fileController = StreamController<Map<String, dynamic>>.broadcast();
  final _progressController =
      StreamController<Map<String, dynamic>>.broadcast();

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
  // Discovery (UDP)
  // ---------------------------------------------------------------------------

  String? _cachedLocalIp;
  String? _cachedBroadcastIp;

  Future<String?> _getLocalIp() async {
    if (_cachedLocalIp != null) return _cachedLocalIp;
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    for (final interface in interfaces) {
      for (final addr in interface.addresses) {
        if (!addr.isLoopback) return _cachedLocalIp = addr.address;
      }
    }
    return null;
  }

  /// Broadcast address of the local network. Assumes a /24 subnet; M2
  /// replaces this with mDNS and per-interface broadcast addresses.
  Future<String> _getBroadcastAddress() async {
    if (_cachedBroadcastIp != null) return _cachedBroadcastIp!;
    final parts = (await _getLocalIp())?.split('.');
    _cachedBroadcastIp = (parts == null || parts.length != 4)
        ? '255.255.255.255'
        : '${parts[0]}.${parts[1]}.${parts[2]}.255';
    log('Broadcast address: $_cachedBroadcastIp');
    return _cachedBroadcastIp!;
  }

  Future<void> startDiscovery({
    required String userId,
    required String name,
    required int tcpPort,
  }) async {
    if (_isDiscovering) return;
    this.userId = userId;
    this.name = name;
    this.tcpPort = tcpPort;
    _isDiscovering = true;
    _cachedLocalIp = null;
    _cachedBroadcastIp = null;

    _udpSocket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      udpPort,
      reuseAddress: true,
    );
    _udpSocket!
      ..broadcastEnabled = true
      ..listen(_onUdpEvent);
    _broadcastTimer = Timer.periodic(
      broadcastInterval,
      (_) => _broadcast('discovery'),
    );
    log('Started discovery');
  }

  Future<void> stopDiscovery() async {
    await _broadcast('off');
    _isDiscovering = false;
    _broadcastTimer?.cancel();
    _broadcastTimer = null;
    _udpSocket?.close();
    _udpSocket = null;
    discoveredPeers.value = [];
    log('Stopped discovery');
  }

  Future<void> _broadcast(String type) async {
    final socket = _udpSocket;
    if (socket == null) return;
    try {
      final bytes = utf8.encode(
        jsonEncode({
          'type': type,
          'userId': userId,
          'name': name,
          'port': tcpPort,
        }),
      );
      socket.send(
        bytes,
        InternetAddress(await _getBroadcastAddress()),
        udpPort,
      );
    } catch (e) {
      log('Broadcast "$type" failed: $e');
    }
  }

  Future<void> _onUdpEvent(RawSocketEvent event) async {
    if (event != RawSocketEvent.read) return;
    final datagram = _udpSocket?.receive();
    if (datagram == null) return;
    try {
      final map =
          jsonDecode(utf8.decode(datagram.data)) as Map<String, dynamic>;
      final peerUserId = map['userId'] as String;
      final peers = List<LanPeer>.of(discoveredPeers.value);

      if (map['type'] == 'off') {
        peers.removeWhere((p) => p.userId == peerUserId);
        discoveredPeers.value = peers;
        return;
      }
      if (map['type'] != 'discovery') return;

      final peerIp = datagram.address.address;
      if (peerUserId == userId && peerIp == await _getLocalIp()) return;
      final peer = LanPeer(
        userId: peerUserId,
        name: map['name'] as String,
        ip: peerIp,
        port: map['port'] as int,
      );
      final i = peers.indexWhere(
        (p) => p.userId == peerUserId && p.ip == peerIp,
      );
      if (i >= 0) {
        if (peers[i].name == peer.name && peers[i].port == peer.port) return;
        peers[i] = peer;
      } else {
        peers.add(peer);
      }
      discoveredPeers.value = peers;
    } catch (e) {
      log('Ignoring malformed discovery packet from ${datagram.address}: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Connections (TCP)
  // ---------------------------------------------------------------------------

  Future<void> startServer() async {
    if (_serverSocket != null) return;
    try {
      _serverSocket = await ServerSocket.bind(InternetAddress.anyIPv4, tcpPort);
      _serverSocket!.listen((s) => _run(_PeerConnection(s, isOutgoing: false)));
      log('TCP server listening on $tcpPort');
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

  /// Opens a connection to [peer] unless one is already established.
  Future<void> connectToPeer(LanPeer peer) async {
    if (_established.containsKey(peer.userId)) return;
    try {
      // Ownership passes to _run, which destroys the socket on close.
      // ignore: close_sinks
      final socket = await Socket.connect(
        peer.ip,
        peer.port,
        timeout: const Duration(seconds: 5),
      );
      unawaited(_run(_PeerConnection(socket, isOutgoing: true)));
    } catch (e) {
      log('Could not connect to $peer: $e');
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
      conn.sendFrame(
        FrameType.connInit,
        utf8.encode(
          jsonEncode({
            'type': 'connection-init',
            'userId': userId,
            'connectionId': const Uuid().v4(),
            'timestamp': DateTime.now().millisecondsSinceEpoch,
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
    switch (frame.type) {
      case FrameType.connInit:
        final map = _json(frame.payload);
        conn.peerId = map['userId'] as String;
        conn.sendFrame(
          FrameType.keyHandshake,
          utf8.encode(await conn.crypto!.publicKeyBase64),
        );

      case FrameType.keyHandshake:
        if (conn.peerId == null) return false; // protocol violation
        await conn.crypto!.establish(utf8.decode(frame.payload));
        return _register(conn);

      case FrameType.chatMessage:
        final enc = _json(frame.payload);
        final plain = await conn.crypto!.decrypt(
          nonce: enc['nonce'] as String,
          cipherText: List<int>.from(enc['cipherText'] as List),
          mac: enc['mac'] as String,
        );
        // `from` is taken from the authenticated connection, not from the
        // payload, so a peer cannot post messages under another id.
        _messageController.add(
          (jsonDecode(utf8.decode(plain)) as Map<String, dynamic>)
            ..['from'] = conn.peerId,
        );

      case FrameType.fileHeader:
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
    connectedPeerIds.value = Set.unmodifiable(_established.keys);
    log('Secure connection established with $peerId');
    return true;
  }

  Future<void> _close(_PeerConnection conn) async {
    _all.remove(conn);
    await conn.incoming?.abort();
    final peerId = conn.peerId;
    if (peerId != null && _established[peerId] == conn) {
      _established.remove(peerId);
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
  ) async {
    final conn = _connectionFor(peer);
    final enc = await conn.crypto!.encrypt(utf8.encode(jsonEncode(message)));
    conn.sendFrame(
      FrameType.chatMessage,
      utf8.encode(
        jsonEncode({
          'nonce': enc.nonce,
          'cipherText': enc.cipherText,
          'mac': enc.mac,
        }),
      ),
    );
  }

  /// Sends one file. Transfers to the same peer are queued, because the
  /// protocol allows only one file in flight per connection.
  Future<void> _sendFileInternal(
    String id,
    LanPeer peer,
    String filePath, {
    String? fileName,
  }) {
    final conn = _connectionFor(peer);
    final result = conn.fileQueue.then(
      (_) => _transmitFile(conn, id, filePath, fileName: fileName),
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
  }) async {
    final key = '${conn.hashCode}:out:$id';
    try {
      final file = File(filePath);
      if (!await file.exists()) {
        throw FileSystemException('File not found', filePath);
      }

      // M1 still encrypts the whole file in one AES-GCM message (v1 wire
      // format). M2 switches to chunked streaming so memory use stays flat.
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
            'fileType': fileKindFromPath(filePath).wireName,
            // The message id, so both sides store the file under the same id.
            // v1.0 sent the current time here; receivers treat it as opaque.
            'timestamp': id,
          }),
        ),
      );

      for (var offset = 0; offset < cipher.length; offset += fileChunkSize) {
        if (!_all.contains(conn)) throw StateError('Connection closed');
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
    _progressController.add({'id': id, 'progress': progress, 'status': status});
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
    String? type,
  ) {
    if (peer is! LanPeer) {
      throw ArgumentError.value(peer, 'peer', 'Not a LanPeer');
    }
    return _sendMessageInternal(peer, {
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
  }) {
    if (peer is! LanPeer) {
      throw ArgumentError.value(peer, 'peer', 'Not a LanPeer');
    }
    return _sendFileInternal(id, peer, filePath, fileName: fileName);
  }

  static Map<String, dynamic> _json(Uint8List bytes) =>
      jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
}

/// One TCP connection and its per-connection state.
class _PeerConnection {
  _PeerConnection(this.socket, {required this.isOutgoing})
    : remoteAddress = socket.remoteAddress.address,
      remotePort = socket.remotePort;

  final Socket socket;
  final bool isOutgoing;
  final String remoteAddress;
  final int remotePort;

  String? peerId;
  PeerCryptoSession? crypto;
  _IncomingFile? incoming;
  Future<void> fileQueue = Future.value();

  void sendFrame(int type, List<int> payload) =>
      socket.add(encodeFrame(type, payload));

  LanPeer asPeer() => LanPeer(
    userId: peerId!,
    name: peerId!,
    ip: remoteAddress,
    port: remotePort,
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
  /// output path inside `received_files`.
  static Future<_IncomingFile> start(
    Map<String, dynamic> header,
    String baseDir,
  ) async {
    if (header['fileSize'] is! int || header['timestamp'] is! String) {
      throw const FormatException('Invalid file header');
    }
    final outDir = Directory(p.join(baseDir, 'received_files'));
    await outDir.create(recursive: true);
    // The sender chooses fileName, so it is untrusted: sanitizing keeps the
    // output inside outDir (v1.0 allowed `../` path traversal).
    final outPath = await uniqueFilePath(
      outDir.path,
      header['fileName'] as String? ?? 'file',
    );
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
