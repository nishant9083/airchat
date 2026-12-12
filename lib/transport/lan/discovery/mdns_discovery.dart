import 'dart:async';
import 'dart:io';

import 'package:airchat/core/logging/log.dart';
import 'package:airchat/transport/lan/discovery/peer_directory.dart';
import 'package:airchat/transport/lan/discovery/udp_discovery.dart';
import 'package:bonsoir/bonsoir.dart';

/// Discovery by mDNS / DNS-SD (Bonjour), through the `bonsoir` plugin.
///
/// Each device registers a `_airchat._tcp` service named after its userId,
/// with TXT attributes `id`, `name` and `v` (protocol version). This works on
/// networks that drop broadcasts but allow multicast, and is the only
/// discovery iOS allows without a special entitlement.
///
/// mDNS reports a service once, so resolved services are re-announced as
/// sightings every [refreshInterval] until the platform reports them lost.
class MdnsDiscovery {
  MdnsDiscovery({this.refreshInterval = const Duration(seconds: 3)});

  static const String serviceType = '_airchat._tcp';

  final Duration refreshInterval;

  BonsoirBroadcast? _broadcast;
  BonsoirDiscovery? _discovery;
  StreamSubscription<BonsoirDiscoveryEvent>? _events;
  Timer? _refresh;
  String? _ownUserId;

  /// Resolved services by service name (= the peer's userId).
  final Map<String, PeerSighting> _known = {};

  final _sightings = StreamController<PeerSighting>.broadcast();
  final _departures = StreamController<String>.broadcast();

  Stream<PeerSighting> get sightings => _sightings.stream;
  Stream<String> get departures => _departures.stream;

  /// Starts advertising and browsing. Errors are logged, not thrown: the
  /// platform may lack mDNS support (e.g. Linux without Avahi), and UDP
  /// discovery still works then.
  Future<void> start(Announcement me) async {
    if (_discovery != null) return;
    _ownUserId = me.userId;
    try {
      final broadcast = BonsoirBroadcast(
        service: BonsoirService(
          name: me.userId,
          type: serviceType,
          port: me.tcpPort,
          attributes: {
            'id': me.userId,
            // TXT values are limited to 255 bytes.
            'name': _truncate(me.name, 200),
            'v': '2',
          },
        ),
      );
      await broadcast.initialize();
      await broadcast.start();
      _broadcast = broadcast;
    } catch (e) {
      log('mDNS advertising unavailable: $e');
    }
    try {
      final discovery = BonsoirDiscovery(type: serviceType);
      await discovery.initialize();
      _events = discovery.eventStream?.listen(
        (event) => _onEvent(discovery, event),
        onError: (Object e) => log('mDNS discovery error: $e'),
      );
      await discovery.start();
      _discovery = discovery;
      _refresh = Timer.periodic(refreshInterval, (_) {
        _known.values.forEach(_sightings.add);
      });
    } catch (e) {
      log('mDNS discovery unavailable: $e');
    }
  }

  Future<void> stop() async {
    _refresh?.cancel();
    _refresh = null;
    await _events?.cancel();
    _events = null;
    try {
      await _discovery?.stop();
      await _broadcast?.stop();
    } catch (e) {
      log('Stopping mDNS failed: $e');
    }
    _discovery = null;
    _broadcast = null;
    _known.clear();
  }

  void _onEvent(BonsoirDiscovery discovery, BonsoirDiscoveryEvent event) {
    switch (event) {
      case BonsoirDiscoveryServiceFoundEvent(:final service):
        if (service.name == _ownUserId) return;
        unawaited(
          service
              .resolve(discovery.serviceResolver)
              .catchError((Object e) => log('mDNS resolve failed: $e')),
        );
      case BonsoirDiscoveryServiceResolvedEvent(:final service) ||
          BonsoirDiscoveryServiceUpdatedEvent(:final service):
        final sighting = sightingFrom(
          name: service.name,
          port: service.port,
          hostAddresses: service.hostAddresses,
          attributes: service.attributes,
          ownUserId: _ownUserId,
        );
        if (sighting == null) return;
        _known[service.name] = sighting;
        _sightings.add(sighting);
      case BonsoirDiscoveryServiceLostEvent(:final service):
        if (_known.remove(service.name) case final s?) {
          _departures.add(s.userId);
        }
      default:
        break;
    }
  }

  /// Turns a resolved service into a sighting, or null if it isn't usable
  /// (our own, no address, bad port).
  static PeerSighting? sightingFrom({
    required String name,
    required int port,
    required List<String> hostAddresses,
    required Map<String, String> attributes,
    String? ownUserId,
  }) {
    final userId = attributes['id'] ?? name;
    if (userId.isEmpty || userId == ownUserId) return null;
    if (port <= 0 || port > 65535) return null;
    final host = pickAddress(hostAddresses);
    if (host == null) return null;
    return PeerSighting(
      userId: userId,
      name: attributes['name'] ?? 'AirChat device',
      host: host,
      port: port,
      source: SightingSource.mdns,
    );
  }

  /// Prefers a routable IPv4 address, then any IPv4, then IPv6 (not
  /// link-local, which would need a scope id to connect).
  static String? pickAddress(List<String> addresses) {
    final parsed = [for (final a in addresses) ?InternetAddress.tryParse(a)];
    for (final a in parsed) {
      if (a.type == InternetAddressType.IPv4 &&
          !a.isLinkLocal &&
          !a.isLoopback) {
        return a.address;
      }
    }
    for (final a in parsed) {
      if (a.type == InternetAddressType.IPv6 &&
          !a.isLinkLocal &&
          !a.isLoopback) {
        return a.address;
      }
    }
    return null;
  }

  static String _truncate(String s, int maxBytes) {
    var out = s;
    while (out.isNotEmpty && _utf8Length(out) > maxBytes) {
      out = String.fromCharCodes(out.runes.toList()..removeLast());
    }
    return out;
  }

  static int _utf8Length(String s) => s.runes.fold(
    0,
    (n, r) =>
        n +
        (r < 0x80
            ? 1
            : r < 0x800
            ? 2
            : r < 0x10000
            ? 3
            : 4),
  );
}
