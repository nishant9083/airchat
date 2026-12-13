import 'dart:convert';
import 'dart:io';

/// What an AirChat QR code carries: enough to find a device on the network
/// and to know its identity key.
///
/// Encoded as `airchat:1?id=…&n=…&h=…&p=…&k=…`:
///
/// | Field | Meaning |
/// |---|---|
/// | `id` | user id |
/// | `n` | display name |
/// | `h` | IP addresses, comma-separated (at most [maxHosts]) |
/// | `p` | TCP port |
/// | `k` | Ed25519 identity public key, base64url without padding |
///
/// See `docs/features/qr.md`.
class ContactCode {
  const ContactCode({
    required this.userId,
    required this.name,
    required this.hosts,
    required this.port,
    required this.publicKey,
  });

  static const scheme = 'airchat';
  static const version = '1';
  static const maxHosts = 8;

  final String userId;
  final String name;
  final List<String> hosts;
  final int port;
  final List<int> publicKey;

  String encode() {
    final query = {
      'id': userId,
      'n': name,
      'h': hosts.take(maxHosts).join(','),
      'p': '$port',
      'k': base64Url.encode(publicKey).replaceAll('=', ''),
    };
    final q = query.entries
        .map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');
    return '$scheme:$version?$q';
  }

  /// Parses a scanned code; null if it isn't a valid AirChat code. Every
  /// field is checked, since anyone can print a QR code.
  static ContactCode? tryParse(String raw) {
    final prefix = '$scheme:$version?';
    if (!raw.startsWith(prefix) || raw.length > 2048) return null;
    final Map<String, String> q;
    try {
      q = Uri.splitQueryString(raw.substring(prefix.length));
    } on FormatException {
      return null;
    }
    final id = q['id'] ?? '';
    final name = (q['n'] ?? '').trim();
    final port = int.tryParse(q['p'] ?? '');
    final hosts = (q['h'] ?? '').split(',').where((h) => h.isNotEmpty).toList();
    final key = _decodeKey(q['k'] ?? '');
    if (id.isEmpty || id.length > 128) return null;
    if (name.isEmpty || name.length > 64) return null;
    if (port == null || port < 1 || port > 65535) return null;
    if (hosts.length > maxHosts ||
        hosts.any((h) => InternetAddress.tryParse(h) == null)) {
      return null;
    }
    if (key == null || key.length != 32) return null;
    return ContactCode(
      userId: id,
      name: name,
      hosts: hosts,
      port: port,
      publicKey: key,
    );
  }

  static List<int>? _decodeKey(String s) {
    try {
      return base64Url.decode(base64Url.normalize(s));
    } on FormatException {
      return null;
    }
  }
}
