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
import 'package:airchat/transport/connection_log.dart';
import 'package:airchat/transport/lan/discovery/address_range.dart';
import 'package:airchat/transport/lan/discovery/mdns_discovery.dart';
import 'package:airchat/transport/lan/discovery/peer_directory.dart';
import 'package:airchat/transport/lan/discovery/udp_discovery.dart';
import 'package:airchat/transport/lan/files/chunk_cipher.dart';
import 'package:airchat/transport/lan/files/file_frames.dart';
import 'package:airchat/transport/lan/files/partial_store.dart';
import 'package:airchat/transport/lan/frame_codec.dart';
import 'package:airchat/transport/lan/lan_peer.dart';
import 'package:airchat/transport/lan/reconnect_backoff.dart';
import 'package:airchat/transport/peer_address_book.dart';
import 'package:airchat/transport/peer_trust.dart';
import 'package:airchat/transport/transfer_progress.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

part 'file_transfer_v2.dart';

/// Whether this device can receive connections (see
/// [LanConnectionService.checkServerNow]).
enum ServerStatus {
  /// The server isn't running (the app hasn't started it yet, or stopped).
  stopped,

  /// Listening, and answers a test connection with a greeting.
  listening,

  /// The port couldn't be opened: another app uses it, or it is blocked.
  notListening,

  /// The port accepts connections but AirChat doesn't answer, even after
  /// restarting the server.
  notResponding,
}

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

  /// Feature name in CONN_INIT: the device takes part in peer exchange
  /// (`peers_want` / `peers`, protocol 4.9).
  static const String featurePeerExchange = 'peers';

  /// At most this many own addresses are announced, and accepted per peer.
  static const int maxAnnouncedAddresses = 8;

  /// Addresses learned from peer exchange are tried for this long.
  static const Duration hintLifetime = Duration(minutes: 10);

  /// A connection whose handshake hasn't finished by then is closed (and
  /// logged). Longer than [connectToAddress]'s own timeout, which reports
  /// a typed address to the user first.
  @visibleForTesting
  Duration handshakeTimeout = const Duration(seconds: 15);

  /// Minimum time between automatic connection attempts to one peer.
  static const Duration reconnectInterval = Duration(seconds: 5);

  /// How long after a connection drops it is first retried: long enough for
  /// the peer to notice too and not race it with a duplicate connection.
  @visibleForTesting
  Duration reconnectAfterDrop = const Duration(seconds: 1);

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

  /// Peers we want a connection to now (queued messages, a call). Retried
  /// every [reconnectInterval].
  final Set<String> _wanted = {};

  /// Peers to keep connected whenever they can be reached (the chat list,
  /// from [addressBook]). Retried with [backoff].
  final Set<String> _autoConnect = {};
  StreamSubscription<Set<String>>? _autoConnectSub;

  final Set<String> _connecting = {};
  final Map<String, DateTime> _lastAttempt = {};

  /// Peers whose last connection came through NAT: they can connect to this
  /// device, but it can't dial them back at the address they came from.
  final ValueNotifier<Set<String>> natPeerIds = ValueNotifier(const {});

  /// Addresses of peers learned from other peers (peer exchange), tried
  /// for [hintLifetime]. Only hints: the handshake decides who answers.
  final Map<String, ({List<(String, int)> addrs, DateTime at})> _hints = {};

  /// The manual scan ("Scan network range") running or last run, for the
  /// scan dialog. Null before the first scan.
  final ValueNotifier<ScanProgress?> scan = ValueNotifier(null);
  int _scanToken = 0;

  /// Sends one probe; the UDP discovery socket in the app.
  @visibleForTesting
  late bool Function(InternetAddress) sendProbe = _udp.probe;

  /// Whether probes can be sent and answered: discovery is running.
  @visibleForTesting
  late bool Function() probeAvailable = () => _udp.isRunning;

  /// Pause between two probes of a manual scan (50 a second).
  @visibleForTesting
  Duration probeGap = const Duration(milliseconds: 20);

  /// Pause between two probes when looking for contacts by itself (20 a
  /// second), and how long answers are awaited after the last probe.
  @visibleForTesting
  Duration autoProbeGap = const Duration(milliseconds: 50);
  @visibleForTesting
  Duration probeReplyWait = const Duration(seconds: 2);

  /// Looking for missing contacts by probing the /24 blocks they were last
  /// seen in: [autoProbeDelay] after discovery starts or the network
  /// changes, then every [autoProbeInterval]; each block at most once per
  /// interval, at most [maxAutoProbeRanges] blocks a round.
  bool Function() autoProbeEnabled = () => true;
  @visibleForTesting
  Duration autoProbeDelay = const Duration(seconds: 30);
  @visibleForTesting
  Duration autoProbeInterval = const Duration(minutes: 10);
  static const int maxAutoProbeRanges = 4;
  Timer? _autoProbeTimer;
  Timer? _autoProbeSoon;
  bool _autoProbing = false;
  final Map<AddressRange, DateTime> _probedAt = {};

  /// Peers a connection is being opened to right now, for "Connecting…".
  final ValueNotifier<Set<String>> connectingPeerIds = ValueNotifier(const {});

  /// Recent connection events, for Settings → Connection log.
  final ConnectionLog connectionLog = ConnectionLog();

  /// Whether this device can receive connections.
  final ValueNotifier<ServerStatus> serverStatus = ValueNotifier(
    ServerStatus.stopped,
  );

  /// How often the server checks that it answers (see [checkServerNow]).
  @visibleForTesting
  Duration selfCheckInterval = const Duration(minutes: 1);

  /// How long the self-check waits for the connection and the greeting.
  @visibleForTesting
  Duration selfCheckTimeout = const Duration(seconds: 3);
  Timer? _selfCheckTimer;
  bool _serverWanted = false;
  StreamSubscription<Socket>? _serverSub;

  /// Makes the server stop taking connections while its port still accepts
  /// them, as seen on an Android phone (see [checkServerNow]).
  @visibleForTesting
  void debugStallServer() => _serverSub?.pause();
  Future<ServerStatus>? _checkingServer;

  /// Retries wanted and auto-connect peers, at their discovered address or
  /// their remembered ones, for networks where discovery doesn't get
  /// through.
  Timer? _reconnectTimer;

  /// Remembers auto-connect peers and the addresses peers were reached at.
  PeerAddressBook addressBook = MemoryPeerAddressBook();

  /// How long auto-connect peers wait between attempts.
  @visibleForTesting
  ReconnectBackoff backoff = ReconnectBackoff();

  /// How long one automatic connection attempt to one address may take.
  @visibleForTesting
  Duration dialTimeout = const Duration(seconds: 3);

  /// This device's addresses; a change means the network changed, even
  /// from one Wi-Fi network to another (same connectivity type).
  @visibleForTesting
  Future<List<String>> Function() listAddresses = listLocalAddresses;

  /// How often [listAddresses] is checked for a change.
  @visibleForTesting
  Duration addressPollInterval = const Duration(seconds: 10);
  Timer? _addressPoll;
  Set<String>? _ownAddresses;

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
    log('Started discovery');
    await _startReconnecting();
  }

  /// Whether known peers are being reconnected. Started with discovery, but
  /// not stopped with it: switching discovery off only stops this device
  /// from announcing itself and listing others. [stopServer] stops it.
  bool _reconnecting = false;

  /// Starts reconnecting known peers, if it isn't running: follows the
  /// auto-connect list, watches this device's addresses and network. Then
  /// tries everyone now (app start, or back from the background).
  Future<void> _startReconnecting() async {
    if (!_reconnecting) {
      _reconnecting = true;
      // The first event after subscribing is the current list.
      _autoConnectSub ??= addressBook.watchAutoConnect().listen(
        _setAutoConnect,
        onError: (Object e) => log('Auto-connect list unavailable: $e'),
      );
      _ownAddresses = await _readOwnAddresses() ?? const {};
      _addressPoll ??= Timer.periodic(
        addressPollInterval,
        (_) => unawaited(_checkNetwork()),
      );
      _autoProbeTimer ??= Timer.periodic(
        autoProbeInterval,
        (_) => unawaited(_autoProbe()),
      );
      if (watchConnectivity) _watchNetwork();
    }
    _retryAllNow('Discovery started');
    unawaited(checkServerNow());
    _scheduleAutoProbe();
  }

  /// Listens to the platform's connectivity events (off in unit tests,
  /// which have no plugin; the address poll still runs).
  @visibleForTesting
  bool watchConnectivity = true;

  /// Only the reconnecting part of [startDiscovery], without broadcast and
  /// mDNS sockets or connectivity events, for tests. [stopDiscovery]
  /// doesn't undo it.
  @visibleForTesting
  Future<void> startReconnectingOnly() {
    watchConnectivity = false;
    return _serial(_startReconnecting);
  }

  @visibleForTesting
  Future<void> stopReconnectingOnly() => _serial(_stopReconnecting);

  Future<void> _stopReconnecting() async {
    _reconnecting = false;
    await _networkSub?.cancel();
    _networkSub = null;
    _networkDebounce?.cancel();
    _addressPoll?.cancel();
    _addressPoll = null;
    _autoProbeTimer?.cancel();
    _autoProbeTimer = null;
    _autoProbeSoon?.cancel();
    _autoProbeSoon = null;
    _probedAt.clear();
    cancelScan();
    _ownAddresses = null;
    await _autoConnectSub?.cancel();
    _autoConnectSub = null;
  }

  /// Stops announcing and listing devices. Reconnecting known peers goes
  /// on, at their remembered and reported addresses. Probing stops: it uses
  /// discovery's socket.
  Future<void> _stopDiscovery() async {
    if (!_isDiscovering) return;
    _isDiscovering = false;
    cancelScan();
    for (final s in _discoverySubs) {
      await s.cancel();
    }
    _discoverySubs.clear();
    await _udp.stop();
    await _mdns.stop();
    _directory.clear();
    log('Stopped discovery');
  }

  /// Feeds a sighting as if discovery heard it, for tests.
  @visibleForTesting
  void debugSighting(PeerSighting s) => _onSighting(s);

  void _onSighting(PeerSighting s) {
    if (s.source == SightingSource.probe) _onProbeAnswer(s);
    // A peer that appears, or moves, may be reachable now; repeated
    // sightings of one that won't connect follow its backoff.
    if (_directory.add(s)) backoff.reset(s.userId);
    _tryAutoConnect(s.userId);
  }

  /// On a network change (Wi-Fi joined or switched, hotspot on, a new
  /// subnet on the same Wi-Fi), interfaces and addresses change: re-read
  /// the broadcast targets, restart mDNS so it registers on the new network,
  /// and retry every peer at once.
  ///
  /// Connectivity events only tell the connection type, so this device's
  /// addresses are also compared every [addressPollInterval]: moving between
  /// two Wi-Fi networks changes them but not the type.
  void _watchNetwork() {
    try {
      var first = true;
      _networkSub = Connectivity().onConnectivityChanged.listen((_) {
        // The first event is the current state, not a change.
        if (first) {
          first = false;
          return;
        }
        _networkDebounce?.cancel();
        _networkDebounce = Timer(
          const Duration(seconds: 1),
          () => unawaited(_checkNetwork(typeChanged: true)),
        );
      }, onError: (Object e) => log('Network change events unavailable: $e'));
    } catch (e) {
      log('Network change events unavailable: $e');
    }
  }

  /// Refreshes discovery and retries everyone if this device's addresses
  /// changed, or [typeChanged] (a connectivity event).
  @visibleForTesting
  Future<void> checkNetworkNow() => _checkNetwork();

  Future<void> _checkNetwork({bool typeChanged = false}) => _serial(() async {
    final before = _ownAddresses;
    if (before == null) return; // not running
    final now = await _readOwnAddresses();
    if (now == null || _ownAddresses == null) return;
    _ownAddresses = now;
    final moved = !setEquals(before, now);
    if (!moved && !typeChanged) return;
    log('Network changed ($before → $now)');
    connectionLog.add(
      ConnectionEvent.network,
      'Network changed: ${_list(before)} → ${_list(now)}',
    );
    if (_isDiscovering) {
      await _udp.refreshTargets();
      await _mdns.stop();
      await _mdns.start(
        Announcement(userId: userId, name: name, tcpPort: tcpPort),
      );
    }
    _retryAllNow('Network changed');
    unawaited(checkServerNow());
    // New network: the blocks contacts were seen in may be reachable now.
    _probedAt.clear();
    _scheduleAutoProbe();
  });

  static String _list(Set<String> addresses) =>
      addresses.isEmpty ? 'no network' : addresses.join(', ');

  Future<Set<String>?> _readOwnAddresses() async {
    try {
      return (await listAddresses()).toSet();
    } catch (e) {
      log('Could not list network interfaces: $e');
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Probing other subnets (protocol 1.1)
  // ---------------------------------------------------------------------------

  /// Probes every address of [range] once ("Scan network range"). Devices
  /// that answer are listed in Nearby, and contacts among them are
  /// connected. Progress is in [scan]; a new scan or [cancelScan] stops
  /// this one. Throws a [StateError] if discovery is off: then nothing can
  /// answer.
  Future<void> scanRange(AddressRange range) async {
    if (!probeAvailable()) {
      throw StateError('Turn on discovery to scan');
    }
    final token = ++_scanToken;
    final own = _ownAddresses ?? await _readOwnAddresses() ?? const {};
    final hosts = [
      for (final h in range.hosts)
        if (!own.contains(h)) h,
    ];
    scan.value = ScanProgress(range: range, sent: 0, total: hosts.length);
    connectionLog.add(
      ConnectionEvent.network,
      'Scanning ${range.label} (${hosts.length} addresses)',
    );
    for (var i = 0; i < hosts.length; i++) {
      if (token != _scanToken || !probeAvailable()) return;
      sendProbe(InternetAddress(hosts[i]));
      if (i % 8 == 7 || i == hosts.length - 1) {
        scan.value = scan.value!.copyWith(sent: i + 1);
      }
      await Future<void>.delayed(probeGap);
    }
    await Future<void>.delayed(probeReplyWait);
    if (token != _scanToken) return;
    final found = scan.value!.found;
    scan.value = scan.value!.copyWith(done: true);
    connectionLog.add(
      ConnectionEvent.network,
      'Scan of ${range.label} done: '
      '${found.isEmpty ? 'no AirChat devices answered' : 'found ${found.values.join(', ')}'}',
    );
  }

  /// Stops the manual scan, if one is running.
  void cancelScan() {
    _scanToken++;
    final current = scan.value;
    if (current != null && !current.done) {
      scan.value = current.copyWith(done: true, cancelled: true);
    }
  }

  void _onProbeAnswer(PeerSighting s) {
    final current = scan.value;
    if (current != null &&
        !current.done &&
        current.range.contains(s.host) &&
        !current.found.containsKey(s.userId)) {
      scan.value = current.copyWith(
        found: {...current.found, s.userId: s.name},
      );
    }
    if (_isTarget(s.userId) &&
        !_established.containsKey(s.userId) &&
        _directory.find(s.userId)?.ip != s.host) {
      connectionLog.add(
        ConnectionEvent.network,
        'Found ${s.name} at ${s.host} by probing',
        peerId: s.userId,
      );
    }
  }

  void _scheduleAutoProbe() {
    _autoProbeSoon?.cancel();
    _autoProbeSoon = Timer(autoProbeDelay, () => unawaited(_autoProbe()));
  }

  /// Looks for the devices it is trying to reach in the /24 blocks they
  /// were last seen in, then stops: for a contact that got a new address
  /// on its old subnet (a new DHCP lease, another floor's access point on
  /// the same network). Blocks this device is on are left to broadcast.
  @visibleForTesting
  Future<void> autoProbeNow() => _autoProbe();

  Future<void> _autoProbe() async {
    if (_autoProbing || !autoProbeEnabled() || !probeAvailable()) return;
    if (scan.value case final s? when !s.done) return; // the user is scanning
    final missing = {..._wanted, ..._autoConnect}
      ..removeAll(_established.keys)
      ..removeWhere((id) => _directory.find(id) != null);
    if (missing.isEmpty) return;

    final own = _ownAddresses ?? await _readOwnAddresses() ?? const {};
    final ownBlocks = {for (final o in own) ?AddressRange.block24(o)};
    final now = DateTime.now();
    final ranges = <AddressRange, Set<String>>{};
    for (final id in missing) {
      final hosts = <String>{
        for (final a in await addressBook.addresses(id)) a.host,
        if (_directory.lastKnown(id) case final p?) p.ip,
      };
      for (final h in hosts) {
        final block = AddressRange.block24(h);
        if (block == null || ownBlocks.contains(block)) continue;
        final last = _probedAt[block];
        if (last != null && now.difference(last) < autoProbeInterval) continue;
        (ranges[block] ??= {}).add(id);
      }
    }
    if (ranges.isEmpty) return;

    _autoProbing = true;
    try {
      for (final MapEntry(key: block, value: ids) in ranges.entries.take(
        maxAutoProbeRanges,
      )) {
        if (ids.every((id) => _directory.find(id) != null)) continue;
        _probedAt[block] = DateTime.now();
        connectionLog.add(
          ConnectionEvent.network,
          'Looking for ${ids.map(_nameOf).join(', ')} in ${block.label}',
        );
        for (final h in block.hosts) {
          if (!probeAvailable() || !autoProbeEnabled()) return;
          // Stop once everyone looked for here has answered.
          if (ids.every((id) => _directory.find(id) != null)) break;
          if (own.contains(h)) continue;
          sendProbe(InternetAddress(h));
          await Future<void>.delayed(autoProbeGap);
        }
      }
    } finally {
      _autoProbing = false;
    }
  }

  /// This device's IPv4 addresses, for "connect by address".
  Future<List<String>> localAddresses() => listLocalAddresses();

  // ---------------------------------------------------------------------------
  // Connections (TCP)
  // ---------------------------------------------------------------------------

  /// Starts the TCP server, and checks every [selfCheckInterval] that it
  /// still answers (see [checkServerNow]).
  Future<void> startServer() async {
    _serverWanted = true;
    if (_serverSocket != null) return;
    if (await _bindServer()) {
      unawaited(
        _partials()
            .then((s) => s.purgeOlderThan(_FileTransferV2.partialMaxAge))
            .catchError((Object e) => log('Purging partial files failed: $e')),
      );
    }
    _selfCheckTimer ??= Timer.periodic(
      selfCheckInterval,
      (_) => unawaited(checkServerNow()),
    );
  }

  Future<bool> _bindServer() async {
    try {
      final server = await ServerSocket.bind(InternetAddress.anyIPv4, tcpPort);
      _serverSub = server.listen(
        (s) => _run(_PeerConnection(s, isOutgoing: false)),
        onError: (Object e) => log('TCP server error: $e'),
      );
      _serverSocket = server;
      serverStatus.value = ServerStatus.listening;
      log('TCP server listening on $tcpPort');
      return true;
    } catch (e) {
      serverStatus.value = ServerStatus.notListening;
      connectionLog.add(
        ConnectionEvent.server,
        "Can't receive connections: port $tcpPort couldn't be opened "
        '(${_reason(e)})',
      );
      return false;
    }
  }

  Future<void> stopServer() async {
    _serverWanted = false;
    // Nothing can reach this device any more: the app is shutting down.
    await _serial(_stopReconnecting);
    _selfCheckTimer?.cancel();
    _selfCheckTimer = null;
    await _serverSocket?.close();
    _serverSocket = null;
    serverStatus.value = ServerStatus.stopped;
    for (final c in _all.toList()) {
      c.socket.destroy();
    }
  }

  /// Checks that this device answers a connection the way another device
  /// would see it: connects to its own port and waits for the greeting.
  ///
  /// A port that accepts connections without AirChat answering looks fine
  /// to everyone but fails every handshake. When that happens the server is
  /// closed and opened again. If the port couldn't be opened, it is tried
  /// again. Runs every [selfCheckInterval], after a network change, and when
  /// the user asks.
  Future<ServerStatus> checkServerNow() {
    if (!_serverWanted) return Future.value(serverStatus.value);
    return _checkingServer ??= _checkServer().whenComplete(
      () => _checkingServer = null,
    );
  }

  Future<ServerStatus> _checkServer() async {
    if (_serverSocket == null) {
      if (!await _bindServer()) return serverStatus.value;
      connectionLog.add(ConnectionEvent.server, 'Receiving connections again');
    }
    if (await _answersGreeting()) {
      serverStatus.value = ServerStatus.listening;
      return ServerStatus.listening;
    }
    connectionLog.add(
      ConnectionEvent.server,
      "This device accepted a test connection but AirChat didn't answer; "
      'restarting the server',
    );
    try {
      await _serverSocket?.close().timeout(selfCheckTimeout);
    } catch (e) {
      log('Closing the TCP server failed: $e');
    }
    _serverSocket = null;
    if (!await _bindServer()) return serverStatus.value;
    if (await _answersGreeting()) {
      connectionLog.add(ConnectionEvent.server, 'Server restarted; answering');
      return ServerStatus.listening;
    }
    serverStatus.value = ServerStatus.notResponding;
    connectionLog.add(
      ConnectionEvent.server,
      "Still not answering after a restart. Restart AirChat if devices can't "
      'connect to this one.',
    );
    return ServerStatus.notResponding;
  }

  Future<bool> _answersGreeting() async {
    Socket? socket;
    try {
      socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        tcpPort,
        timeout: selfCheckTimeout,
      );
      final frame = await const FrameDecoder()
          .bind(socket)
          .first
          .timeout(selfCheckTimeout);
      return frame.type == FrameType.connInit;
    } catch (_) {
      return false;
    } finally {
      socket?.destroy();
    }
  }

  void _setConnecting(String peerId, {required bool on}) {
    final changed = on ? _connecting.add(peerId) : _connecting.remove(peerId);
    if (changed) connectingPeerIds.value = Set.unmodifiable(_connecting);
  }

  /// A short reason for a failed connection, for the log.
  static String _reason(Object e) => switch (e) {
    SocketException(:final osError?) => osError.message.trim(),
    SocketException(:final message) => message,
    TimeoutException() => 'timed out',
    _ => '$e',
  };

  /// The best name known for [peerId], for the log.
  String _nameOf(String peerId) =>
      _established[peerId]?.peerName ??
      _discoveredName(peerId) ??
      _directory.lastKnown(peerId)?.name ??
      peerId;

  /// Marks [peerId] as wanted now (or not): it has queued messages or a
  /// call. Wanted peers are retried every [reconnectInterval]; see also
  /// [addressBook]'s auto-connect peers, retried with [backoff].
  void setWanted(String peerId, {required bool wanted}) {
    if (wanted) {
      _wanted.add(peerId);
      _tryAutoConnect(peerId);
    } else {
      _wanted.remove(peerId);
    }
    _updateReconnectTimer();
  }

  /// The auto-connect peers changed (from [addressBook]).
  void _setAutoConnect(Set<String> ids) {
    final added = ids.difference(_autoConnect);
    _autoConnect
      ..clear()
      ..addAll(ids);
    _updateReconnectTimer();
    added.forEach(_tryAutoConnect);
    if (added.isNotEmpty) _broadcastWants();
  }

  bool _isTarget(String peerId) =>
      _wanted.contains(peerId) || _autoConnect.contains(peerId);

  void _updateReconnectTimer() {
    if (_wanted.isEmpty && _autoConnect.isEmpty) {
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
      return;
    }
    _reconnectTimer ??= Timer.periodic(reconnectInterval, (_) {
      for (final id in {..._wanted, ..._autoConnect}) {
        _tryAutoConnect(id);
      }
    });
  }

  /// Tries [peerId] now at every address known for it, whatever its backoff
  /// and auto-connect setting (the user asked).
  void connectNow(String peerId) {
    if (_established.containsKey(peerId)) return;
    backoff.reset(peerId);
    _lastAttempt[peerId] = DateTime.now();
    unawaited(_dial(peerId));
  }

  /// Something changed that may make every peer reachable (network change,
  /// discovery restarted): try them all now, starting their backoff over.
  void _retryAllNow(String reason) {
    final targets = {..._wanted, ..._autoConnect}..removeAll(_established.keys);
    if (targets.isEmpty) return;
    log('$reason: trying ${targets.length} peer(s) now');
    backoff.resetAll();
    _lastAttempt.clear();
    targets.forEach(_tryAutoConnect);
    _broadcastWants();
  }

  /// Connects to a wanted or auto-connect peer, at most once per
  /// [reconnectInterval]. Auto-connect peers are also held back by
  /// [backoff]; wanted ones (a message is waiting) are not.
  void _tryAutoConnect(String peerId) {
    if (!_isTarget(peerId) ||
        _established.containsKey(peerId) ||
        _connecting.contains(peerId)) {
      return;
    }
    final now = DateTime.now();
    final last = _lastAttempt[peerId];
    if (last != null && now.difference(last) < reconnectInterval) return;
    if (!_wanted.contains(peerId) && !backoff.isDue(peerId)) return;
    _lastAttempt[peerId] = now;
    unawaited(_dial(peerId));
  }

  /// Tries [peerId]'s addresses one after another until one accepts: where
  /// discovery sees it now, then where it was reached before (see
  /// [candidateAddresses]).
  ///
  /// The attempt counts for [backoff] when it ends, so a reset while it runs
  /// isn't lost; a handshake that completes clears it again.
  Future<void> _dial(String peerId) async {
    if (_connecting.contains(peerId)) return;
    _setConnecting(peerId, on: true);
    try {
      for (final (host, port) in await candidateAddresses(peerId)) {
        if (_established.containsKey(peerId)) return;
        try {
          // Ownership passes to _run, which destroys the socket on close.
          // ignore: close_sinks
          final socket = await Socket.connect(host, port, timeout: dialTimeout);
          unawaited(
            _run(
              _PeerConnection(socket, isOutgoing: true)..announcedPort = port,
            ),
          );
          return;
        } catch (e) {
          log('Could not connect to $peerId at $host:$port: $e');
          connectionLog.add(
            ConnectionEvent.failed,
            'Could not reach ${_nameOf(peerId)} at $host:$port '
            '(${_reason(e)})',
            peerId: peerId,
          );
        }
      }
    } finally {
      _setConnecting(peerId, on: false);
      if (!_established.containsKey(peerId)) backoff.attempted(peerId);
    }
  }

  /// Where to look for [peerId], best first and without repeats: its
  /// current discovery sighting, its remembered addresses (most recently
  /// successful first), and the last address seen this run.
  @visibleForTesting
  Future<List<(String, int)>> candidateAddresses(String peerId) async {
    final seen = <String>{};
    final result = <(String, int)>[];
    void add(String host, int port) {
      if (seen.add('$host:$port')) result.add((host, port));
    }

    if (_directory.find(peerId) case final peer?) add(peer.ip, peer.port);
    if (_hints[peerId] case final hint?) {
      if (DateTime.now().difference(hint.at) < hintLifetime) {
        for (final (host, port) in hint.addrs) {
          add(host, port);
        }
      } else {
        _hints.remove(peerId);
      }
    }
    try {
      for (final a in await addressBook.addresses(peerId)) {
        add(a.host, a.port);
      }
    } catch (e) {
      log('Could not read addresses of $peerId: $e');
    }
    if (_directory.lastKnown(peerId) case final peer?) {
      add(peer.ip, peer.port);
    }
    return result;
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
    final Socket socket;
    try {
      socket = await Socket.connect(host, port, timeout: timeout);
    } catch (e) {
      connectionLog.add(
        ConnectionEvent.failed,
        'Nobody answered at $host:$port (${_reason(e)})',
      );
      rethrow;
    }
    final conn = _PeerConnection(socket, isOutgoing: true)
      ..announcedPort = port;
    unawaited(_run(conn));
    return conn.ready.future.timeout(
      timeout,
      onTimeout: () {
        conn.quietClose = true;
        socket.destroy();
        connectionLog.add(
          ConnectionEvent.failed,
          '$host:$port accepted the connection but AirChat there didn\'t '
          'answer within ${timeout.inSeconds} s. A firewall may be dropping '
          'the traffic, or AirChat on that device has stopped answering.',
        );
        throw TimeoutException('No AirChat handshake from $host:$port');
      },
    );
  }

  /// Opens a connection to [peer] unless one is already established.
  Future<void> connectToPeer(LanPeer peer) async {
    if (_established.containsKey(peer.userId)) return;
    _setConnecting(peer.userId, on: true);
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
      connectionLog.add(
        ConnectionEvent.failed,
        'Could not reach ${peer.name} at ${peer.ip}:${peer.port} '
        '(${_reason(e)})',
        peerId: peer.userId,
      );
    } finally {
      _setConnecting(peer.userId, on: false);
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
    // A device that accepts the connection but never answers (or a peer
    // that stops halfway) would hold it open for ever: no keepalive runs
    // before the handshake.
    final guard = Timer(handshakeTimeout, () {
      if (!conn.registered) conn.socket.destroy();
    });
    try {
      conn.socket.setOption(SocketOption.tcpNoDelay, true);
      conn.crypto = await PeerCryptoSession.create();
      final id = identity;
      final ownAddresses = id == null
          ? const <String>{}
          : _ownAddresses ?? await _readOwnAddresses() ?? const <String>{};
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
              // Where this device is, so the peer can tell NAT and share
              // it with contacts (protocol 4.9).
              'addrs': [...ownAddresses.take(maxAnnouncedAddresses)],
              'features': const [featurePeerExchange],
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
      guard.cancel();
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
        conn
          ..peerAddrs = _ipv4List(map['addrs'], max: maxAnnouncedAddresses)
          ..features = {
            if (map['features'] case final List<dynamic> f)
              for (final x in f.take(16))
                if (x is String) x,
          };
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
            conn.quietClose = true;
            connectionLog.add(
              ConnectionEvent.failed,
              'Refused ${conn.peerName ?? peerId} at ${conn.remoteAddress}: '
              'its handshake signature is invalid',
              peerId: peerId,
            );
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
        if (!trusted) {
          conn.quietClose = true;
          connectionLog.add(
            ConnectionEvent.failed,
            'Refused ${conn.peerName ?? peerId} at ${conn.remoteAddress}: its '
            "security key doesn't match the one on record (see the chat)",
            peerId: peerId,
          );
          return false;
        }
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
        switch (message['type']) {
          case 'receipt':
            if (conn.protocol >= 2) _receiptController.add(message);
          case 'peers_want' || 'peers':
            if (conn.protocol >= 2) _onPeerExchange(conn, message);
          default:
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
      if (initiator != preferredInitiator) {
        conn.quietClose = true; // a duplicate, not a failure
        return false;
      }
      existing.socket.destroy();
    }
    _established[peerId] = conn;
    conn.registered = true;
    connectedPeerIds.value = Set.unmodifiable(_established.keys);
    _detectNat(conn);
    _rememberAddress(conn);
    backoff.succeeded(peerId);
    _hints.remove(peerId);
    _storeAddress(conn);
    connectionLog.add(
      ConnectionEvent.connected,
      conn.isOutgoing
          ? 'Connected to ${conn.peerName ?? peerId} at '
                '${conn.remoteAddress}:${conn.remotePort} (v${conn.protocol})'
          : '${conn.peerName ?? peerId} connected from '
                '${conn.remoteAddress} (v${conn.protocol})'
                '${conn.peerBehindNat ? ', through NAT: it has to connect '
                          'to this device, this device can\'t reach it' : ''}',
      peerId: peerId,
    );
    if (!conn.ready.isCompleted) conn.ready.complete(peerId);
    _connectedController.add(peerId);
    _startPeerExchange(conn);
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
    // An outgoing connection reached the peer where we dialled: that is
    // where it is now, even if an older sighting says otherwise. An
    // incoming one may come through NAT, so a sighting is kept if there is
    // one.
    final outgoing = conn.isOutgoing;
    _directory.add(
      PeerSighting(
        userId: peerId,
        name: conn.peerName ?? known?.name ?? conn.remoteAddress,
        host: outgoing ? conn.remoteAddress : known?.ip ?? conn.remoteAddress,
        port: outgoing ? port : known?.port ?? port,
        source: SightingSource.direct,
      ),
    );
  }

  /// Saves where the connection reached its peer, for reconnecting after a
  /// restart or when discovery can't see it.
  void _storeAddress(_PeerConnection conn) {
    final port = conn.announcedPort;
    if (port == null) return; // incoming v1: its server port is unknown
    // Behind NAT, the address it came from is the router's: can't be dialled.
    if (conn.peerBehindNat) return;
    unawaited(
      addressBook
          .remember(
            conn.peerId!,
            host: conn.remoteAddress,
            port: port,
            source: conn.isOutgoing
                ? AddressSource.dialed
                : AddressSource.incoming,
          )
          .catchError(
            (Object e) => log('Could not save the address of a peer: $e'),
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
    if (!conn.registered && !conn.quietClose && _serverSocket != null) {
      _logIncompleteHandshake(conn);
    }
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
      if (_serverSocket != null) {
        connectionLog.add(
          ConnectionEvent.dropped,
          'Connection to ${conn.peerName ?? peerId} '
          '(${conn.remoteAddress}) closed',
          peerId: peerId,
        );
      }
      // Dropped (network change, Wi-Fi blip, peer restarted): try again
      // straight away, then with backoff. Not while shutting down.
      if (_serverSocket != null && _isTarget(peerId)) {
        backoff.reset(peerId);
        _lastAttempt.remove(peerId);
        Timer(reconnectAfterDrop, () => _tryAutoConnect(peerId));
        // Ask the devices still connected to say where it shows up next.
        _broadcastWants();
      }
    }
    conn.socket.destroy();
  }

  // ---------------------------------------------------------------------------
  // NAT and peer exchange (protocol 4.9)
  // ---------------------------------------------------------------------------

  /// A peer that connected from an address it doesn't have itself came
  /// through NAT: its router rewrote the address. Peers that don't announce
  /// their addresses (older versions) are never taken for NAT.
  void _detectNat(_PeerConnection conn) {
    final peerId = conn.peerId!;
    conn.peerBehindNat =
        !conn.isOutgoing &&
        conn.peerAddrs.isNotEmpty &&
        !conn.peerAddrs.contains(conn.remoteAddress);
    final nat = {...natPeerIds.value};
    final changed = conn.peerBehindNat ? nat.add(peerId) : nat.remove(peerId);
    if (changed) natPeerIds.value = Set.unmodifiable(nat);
  }

  bool _exchanges(_PeerConnection c) =>
      c.registered &&
      c.protocol >= 2 &&
      c.features.contains(featurePeerExchange);

  /// After a handshake: ask the new peer about the devices this one is
  /// looking for, and tell the peers that asked about the new one where it
  /// is.
  void _startPeerExchange(_PeerConnection conn) {
    if (_exchanges(conn)) _sendWants(conn);
    final peerId = conn.peerId!;
    for (final other in _established.values) {
      if (other == conn || !_exchanges(other)) continue;
      if (!other.wants.contains(peerId)) continue;
      final entry = _exchangeEntry(conn);
      if (entry == null) return;
      _sendExchange(other, {
        'type': 'peers',
        'peers': [entry],
      });
    }
  }

  /// Sends every exchanging peer the list of devices this one is looking
  /// for (wanted and auto-connect, not connected).
  void _broadcastWants() {
    for (final c in _established.values.toList()) {
      if (_exchanges(c)) _sendWants(c);
    }
  }

  void _sendWants(_PeerConnection conn) {
    final ids = {..._wanted, ..._autoConnect}
      ..removeAll(_established.keys)
      ..remove(conn.peerId);
    _sendExchange(conn, {
      'type': 'peers_want',
      'ids': [...ids.take(maxWants)],
    });
  }

  void _sendExchange(_PeerConnection conn, Map<String, dynamic> message) =>
      unawaited(
        _sendOn(conn, message).catchError(
          (Object e) => log('Peer exchange with ${conn.peerId} failed: $e'),
        ),
      );

  /// What this device can tell others about the connected peer of [c]:
  /// where it reached it (unless that was its NAT router) and the addresses
  /// it announced, with its server port.
  Map<String, dynamic>? _exchangeEntry(_PeerConnection c) {
    final port = c.announcedPort;
    if (port == null) return null;
    final addrs =
        <String>{if (!c.peerBehindNat) c.remoteAddress, ...c.peerAddrs}.where(
          (a) => InternetAddress.tryParse(a)?.type == InternetAddressType.IPv4,
        );
    if (addrs.isEmpty) return null;
    return {
      'userId': c.peerId,
      'port': port,
      'addrs': [...addrs.take(maxAnnouncedAddresses)],
    };
  }

  /// At most this many ids are asked about, or answered, per message.
  static const int maxWants = 100;

  void _onPeerExchange(_PeerConnection conn, Map<String, dynamic> message) {
    switch (message['type']) {
      case 'peers_want':
        final ids = <String>{
          if (message['ids'] case final List<dynamic> list)
            for (final id in list.take(maxWants))
              if (id is String && id.isNotEmpty) id,
        };
        conn.wants = ids;
        // Only about devices it already knows (it asked by id), and only
        // those connected here now.
        final entries = [
          for (final id in ids)
            if (id != conn.peerId)
              if (_established[id] case final c?) ?_exchangeEntry(c),
        ];
        if (entries.isNotEmpty) {
          _sendExchange(conn, {'type': 'peers', 'peers': entries});
        }
      case 'peers':
        final list = message['peers'];
        if (list is! List) return;
        for (final raw in list.take(maxWants)) {
          if (raw is! Map) continue;
          final id = raw['userId'];
          final port = raw['port'];
          if (id is! String || id == userId || id == conn.peerId) continue;
          if (!_isTarget(id) || _established.containsKey(id)) continue;
          if (port is! int || port <= 0 || port > 65535) continue;
          final addrs = _ipv4List(raw['addrs'], max: maxAnnouncedAddresses);
          if (addrs.isEmpty) continue;
          _hints[id] = (
            addrs: [for (final a in addrs) (a, port)],
            at: DateTime.now(),
          );
          connectionLog.add(
            ConnectionEvent.network,
            '${conn.peerName ?? conn.peerId} says ${_nameOf(id)} is at '
            '${addrs.map((a) => '$a:$port').join(', ')}',
            peerId: id,
          );
          backoff.reset(id);
          _lastAttempt.remove(id);
          _tryAutoConnect(id);
        }
    }
  }

  /// Valid IPv4 addresses from an untrusted JSON list, without repeats.
  static List<String> _ipv4List(Object? raw, {required int max}) {
    if (raw is! List) return const [];
    final out = <String>{};
    for (final x in raw.take(max * 2)) {
      if (x is! String) continue;
      final a = InternetAddress.tryParse(x);
      if (a == null || a.type != InternetAddressType.IPv4) continue;
      out.add(a.address);
      if (out.length == max) break;
    }
    return out.toList();
  }

  /// Logs a connection that closed before its handshake finished: the
  /// signature of a firewall dropping traffic, or of a device whose AirChat
  /// accepts connections without answering. The self-check's own test
  /// connections (loopback) aren't logged.
  void _logIncompleteHandshake(_PeerConnection conn) {
    if (InternetAddress.tryParse(conn.remoteAddress)?.isLoopback ?? false) {
      return;
    }
    final who = conn.peerId == null ? '' : ' (${_nameOf(conn.peerId!)})';
    connectionLog.add(
      ConnectionEvent.failed,
      conn.isOutgoing
          ? 'Connected to ${conn.remoteAddress}:${conn.remotePort}$who but '
                "the handshake didn't finish"
          : 'A device at ${conn.remoteAddress}$who connected but the '
                "handshake didn't finish",
      peerId: conn.peerId,
    );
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
        await conn.flush();
        _emitProgress(key, id, end / cipher.length, TransferStatus.inProgress);
      }
      conn.sendFrame(FrameType.fileEnd, const []);
      await conn.flush();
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

  /// Closed on purpose (refused, a duplicate, timed out and already
  /// logged): not logged as an incomplete handshake.
  bool quietClose = false;

  /// The addresses the peer announced in CONN_INIT (v2, `addrs`).
  List<String> peerAddrs = const [];

  /// Features the peer announced in CONN_INIT (`features`).
  Set<String> features = const {};

  /// It connected from an address it doesn't have: through NAT.
  bool peerBehindNat = false;

  /// Devices this peer asked about (`peers_want`).
  Set<String> wants = const {};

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
    final worker = await ChunkCipherWorker.start(
      await crypto!.exportKeyBytes(),
    );
    log(
      'File chunks with $peerId: '
      '${worker.isNative ? 'native AES-GCM (BoringSSL)' : 'pure-Dart AES-GCM'}',
    );
    return worker;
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

  /// The flush in progress, if any. While it runs the socket refuses
  /// writes ("StreamSink is bound to a stream"), so frames wait in
  /// [_held] and go out as soon as it ends.
  Future<void>? _flushing;
  final List<List<int>> _held = [];

  /// Writes a frame. Safe to call at any time, also while a file transfer
  /// is waiting in [flush]: a ping, its answer or a message sent then used
  /// to throw, and that closed the connection mid-transfer.
  void sendFrame(int type, List<int> payload) {
    final bytes = encodeFrame(type, payload);
    if (_flushing != null) {
      _held.add(bytes);
    } else {
      socket.add(bytes);
    }
  }

  /// Waits until everything written so far, held frames included, is
  /// handed to the OS. Only one flush runs; callers share it.
  Future<void> flush() => _flushing ??= _flushAll();

  Future<void> _flushAll() async {
    try {
      do {
        for (final bytes in _held) {
          socket.add(bytes);
        }
        _held.clear();
        await socket.flush();
      } while (_held.isNotEmpty);
    } finally {
      _flushing = null;
    }
  }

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

/// A manual scan's progress ([LanConnectionService.scan]).
@immutable
class ScanProgress {
  const ScanProgress({
    required this.range,
    required this.sent,
    required this.total,
    this.found = const {},
    this.done = false,
    this.cancelled = false,
  });

  final AddressRange range;

  /// Probes sent so far, of [total].
  final int sent;
  final int total;

  /// Devices that answered: userId → name.
  final Map<String, String> found;

  /// Finished (all probes sent and answers awaited) or [cancelled].
  final bool done;
  final bool cancelled;

  ScanProgress copyWith({
    int? sent,
    Map<String, String>? found,
    bool? done,
    bool? cancelled,
  }) => ScanProgress(
    range: range,
    sent: sent ?? this.sent,
    total: total,
    found: found ?? this.found,
    done: done ?? this.done,
    cancelled: cancelled ?? this.cancelled,
  );
}
