import 'package:flutter/foundation.dart';

/// A range of IPv4 addresses to probe, typed by the user ("Scan network
/// range") or derived from a contact's last known address.
///
/// Accepted forms:
/// - `10.20.0.0/22`: a CIDR block (prefix 22 to 32);
/// - `10.20.1.10-10.20.3.200` or `10.20.1.10-200`: first to last address;
/// - `10.20.1`, `10.20.1.*` or `10.20.1.x`: the /24 block.
///
/// At most [maxHosts] addresses, so a typo can't start a scan of a whole
/// /8 (and set off a company's intrusion detection).
@immutable
class AddressRange {
  const AddressRange._(this.first, this.last, this.label);

  /// First and last address, as 32-bit numbers, both included.
  final int first;
  final int last;

  /// How the range is shown: CIDR when it is one, otherwise first–last.
  final String label;

  /// The most addresses one range may cover: a /22.
  static const int maxHosts = 1024;

  int get length => last - first + 1;

  /// The addresses to probe, in order.
  Iterable<String> get hosts sync* {
    for (var n = first; n <= last; n++) {
      yield format(n);
    }
  }

  bool contains(String address) {
    final n = _parseIp(address);
    return n != null && n >= first && n <= last;
  }

  /// The /24 block around [address], without its network and broadcast
  /// addresses. Null if [address] isn't IPv4.
  static AddressRange? block24(String address) {
    final n = _parseIp(address);
    if (n == null) return null;
    final base = n & 0xFFFFFF00;
    return AddressRange._(base + 1, base + 254, '${format(base)}/24');
  }

  /// Parses what the user typed. Throws a [FormatException] whose message
  /// can be shown as is.
  static AddressRange parse(String input) {
    final text = input.trim().toLowerCase();
    if (text.isEmpty) throw const FormatException('Type a range to scan');

    // 10.20.1 / 10.20.1.* / 10.20.1.x
    final short = RegExp(r'^(\d+\.\d+\.\d+)(\.[*x])?$').firstMatch(text);
    if (short != null) {
      final base = _parseIp('${short[1]}.0');
      if (base == null) throw _bad;
      return block24(format(base))!;
    }

    // CIDR
    final slash = text.indexOf('/');
    if (slash >= 0) {
      final ip = _parseIp(text.substring(0, slash));
      final prefix = int.tryParse(text.substring(slash + 1));
      if (ip == null || prefix == null || prefix < 0 || prefix > 32) {
        throw _bad;
      }
      if (prefix < 22) {
        throw const FormatException(
          'That range is too large: scan at most 1024 addresses (a /22)',
        );
      }
      final size = 1 << (32 - prefix);
      final base = ip & ~(size - 1) & 0xFFFFFFFF;
      final label = '${format(base)}/$prefix';
      // Leave out the network and broadcast addresses of real subnets.
      return size > 2
          ? AddressRange._(base + 1, base + size - 2, label)
          : AddressRange._(base, base + size - 1, label);
    }

    // first-last, or first-lastOctet
    final dash = text.indexOf('-');
    if (dash >= 0) {
      final from = _parseIp(text.substring(0, dash).trim());
      final rest = text.substring(dash + 1).trim();
      int? to;
      if (RegExp(r'^\d+$').hasMatch(rest) && from != null) {
        final octet = int.parse(rest);
        if (octet <= 255) to = (from & 0xFFFFFF00) + octet;
      } else {
        to = _parseIp(rest);
      }
      if (from == null || to == null) throw _bad;
      if (to < from) {
        throw const FormatException('The range ends before it starts');
      }
      return _checked(from, to, '${format(from)}–${format(to)}');
    }

    final one = _parseIp(text);
    if (one == null) throw _bad;
    return AddressRange._(one, one, format(one));
  }

  static AddressRange _checked(int first, int last, String label) {
    if (last - first + 1 > maxHosts) {
      throw const FormatException(
        'That range is too large: scan at most 1024 addresses (a /22)',
      );
    }
    return AddressRange._(first, last, label);
  }

  static const _bad = FormatException(
    'Not a range. Examples: 10.20.0.0/22, 10.20.1.10-200, 10.20.1',
  );

  static int? _parseIp(String s) {
    final parts = s.split('.');
    if (parts.length != 4) return null;
    var n = 0;
    for (final p in parts) {
      if (!RegExp(r'^\d{1,3}$').hasMatch(p)) return null;
      final v = int.parse(p);
      if (v > 255) return null;
      n = (n << 8) | v;
    }
    return n;
  }

  static String format(int n) =>
      '${(n >> 24) & 255}.${(n >> 16) & 255}.${(n >> 8) & 255}.${n & 255}';

  @override
  bool operator ==(Object other) =>
      other is AddressRange && other.first == first && other.last == last;

  @override
  int get hashCode => Object.hash(first, last);

  @override
  String toString() => label;
}
