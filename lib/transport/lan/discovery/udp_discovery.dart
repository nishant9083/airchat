import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airchat/core/logging/log.dart';
import 'package:airchat/transport/lan/discovery/peer_directory.dart';
import 'package:flutter/foundation.dart';

/// What this device announces about itself.
@immutable
class Announcement {
  const Announcement({
    required this.userId,
    required this.name,
    required this.tcpPort,
  });

  final String userId;
  final String name;
  final int tcpPort;
}

/// Discovery by UDP broadcast, compatible with every AirChat version.
///
/// Every [interval] it sends `{"type":"discovery","userId","name","port"}`
/// to the broadcast address of **each** network interface, plus the limited
/// broadcast address `255.255.255.255`. On [stop] it sends `"off"` so others
/// drop it at once. See `docs/transport/protocol.md`.
class UdpDiscovery {
  UdpDiscovery({
    this.port = 40401,
    this.interval = const Duration(seconds: 2),
    @visibleForTesting Future<List<InternetAddress>> Function()? targets,
  }) : _targets = targets ?? broadcastTargets;

  final int port;
  final Duration interval;
  final Future<List<InternetAddress>> Function() _targets;

  RawDatagramSocket? _socket;
  Timer? _timer;
  Announcement? _me;
  List<InternetAddress> _currentTargets = const [];

  final _sightings = StreamController<PeerSighting>.broadcast();
  final _departures = StreamController<String>.broadcast();

  Stream<PeerSighting> get sightings => _sightings.stream;

  /// User ids of peers that announced they are leaving.
  Stream<String> get departures => _departures.stream;

  bool get isRunning => _socket != null;

  Future<void> start(Announcement me) async {
    if (_socket != null) return;
    _me = me;
    final socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      port,
      reuseAddress: true,
    );
    socket
      ..broadcastEnabled = true
      ..listen((event) {
        if (event == RawSocketEvent.read) _receive();
      });
    _socket = socket;
    await refreshTargets();
    _timer = Timer.periodic(interval, (_) => _send('discovery'));
    _send('discovery');
  }

  /// Re-reads the network interfaces. Call after a network change.
  Future<void> refreshTargets() async {
    try {
      _currentTargets = await _targets();
      log('Broadcasting to ${_currentTargets.map((a) => a.address)}');
    } catch (e) {
      log('Could not list network interfaces: $e');
    }
  }

  Future<void> stop() async {
    if (_socket == null) return;
    _send('off');
    _timer?.cancel();
    _timer = null;
    _socket?.close();
    _socket = null;
  }

  void _send(String type) {
    final socket = _socket;
    final me = _me;
    if (socket == null || me == null) return;
    final bytes = utf8.encode(
      jsonEncode({
        'type': type,
        'userId': me.userId,
        'name': me.name,
        'port': me.tcpPort,
      }),
    );
    for (final target in _currentTargets) {
      try {
        socket.send(bytes, target, port);
      } catch (e) {
        // One unreachable interface must not stop the others.
        log('Broadcast to ${target.address} failed: $e');
      }
    }
  }

  void _receive() {
    final datagram = _socket?.receive();
    if (datagram == null) return;
    final sighting = parsePacket(
      datagram.data,
      from: datagram.address.address,
      ownUserId: _me?.userId,
    );
    switch (sighting) {
      case (final String userId, null):
        _departures.add(userId);
      case (_, final PeerSighting s):
        _sightings.add(s);
      case null:
        break;
    }
  }

  /// Parses a discovery datagram. Returns null for packets to ignore
  /// (malformed, or from this device), `(userId, null)` for a goodbye, and
  /// `(userId, sighting)` for an announce.
  @visibleForTesting
  static (String, PeerSighting?)? parsePacket(
    List<int> data, {
    required String from,
    String? ownUserId,
  }) {
    try {
      final map = jsonDecode(utf8.decode(data));
      if (map is! Map<String, dynamic>) return null;
      final userId = map['userId'];
      if (userId is! String || userId.isEmpty || userId == ownUserId) {
        return null;
      }
      switch (map['type']) {
        case 'off':
          return (userId, null);
        case 'discovery':
          final name = map['name'];
          final port = map['port'];
          if (name is! String || port is! int || port <= 0 || port > 65535) {
            return null;
          }
          return (
            userId,
            PeerSighting(
              userId: userId,
              name: name,
              host: from,
              port: port,
              source: SightingSource.broadcast,
            ),
          );
      }
    } catch (_) {
      // Malformed packets are ignored.
    }
    return null;
  }
}

/// The broadcast address of every non-loopback IPv4 interface, plus
/// `255.255.255.255`.
///
/// Dart doesn't expose netmasks, so each interface's address is assumed to
/// be in a /24 network (true for nearly all home networks and phone
/// hotspots). The limited broadcast and mDNS cover the other cases.
Future<List<InternetAddress>> broadcastTargets() async {
  final targets = <String>{'255.255.255.255'};
  for (final interface in await NetworkInterface.list(
    type: InternetAddressType.IPv4,
  )) {
    for (final address in interface.addresses) {
      if (address.isLoopback || address.isLinkLocal) continue;
      final parts = address.address.split('.');
      if (parts.length == 4) {
        targets.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
      }
    }
  }
  return [for (final t in targets) InternetAddress(t)];
}

/// This device's IPv4 addresses on the local network, for showing to the
/// user ("connect by address").
Future<List<String>> listLocalAddresses() async {
  final result = <String>[];
  for (final interface in await NetworkInterface.list(
    type: InternetAddressType.IPv4,
  )) {
    for (final address in interface.addresses) {
      if (!address.isLoopback && !address.isLinkLocal) {
        result.add(address.address);
      }
    }
  }
  return result;
}
