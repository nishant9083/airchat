import 'package:airchat/core/logging/log.dart';
import 'package:airchat/data/repositories/identity_repository.dart';
import 'package:airchat/features/qr/contact_code.dart';

/// What scanning a code did to the contact's key.
enum CodeTrust {
  /// The key is now on record and marked verified: first contact, or the
  /// same key as before.
  verified,

  /// A changed key was waiting for approval and the code confirms it; it is
  /// accepted and verified.
  changeAccepted,

  /// The code's key differs from the key on record. Nothing was changed.
  mismatch,

  /// The code is this device's own.
  ownCode,
}

/// The outcome of [ContactCodeHandler.use].
class CodeResult {
  const CodeResult(this.trust, {this.connected = false});

  final CodeTrust trust;

  /// Whether the device is connected afterwards.
  final bool connected;
}

/// Acts on a scanned [ContactCode]: records the key it carries as verified
/// and connects to the device.
///
/// Scanning happens in person, so the code's key is trusted: for a new
/// contact it is stored before connecting, so a different device answering
/// at that address with another key is refused by the handshake. A code
/// whose key differs from the one on record is never accepted silently.
class ContactCodeHandler {
  ContactCodeHandler({
    required this.ownUserId,
    required this.identities,
    required this.ensurePeer,
    required this.isConnected,
    required this.connect,
  });

  final String ownUserId;
  final IdentityRepository identities;
  final Future<void> Function(String peerId, String name) ensurePeer;
  final bool Function(String peerId) isConnected;

  /// Connects to `host:port`; completes with the peer id that answered.
  final Future<String> Function(String host, int port) connect;

  Future<CodeResult> use(ContactCode code) async {
    if (code.userId == ownUserId) return const CodeResult(CodeTrust.ownCode);

    final known = await identities.find(code.userId);
    final CodeTrust trust;
    if (known == null) {
      await identities.remember(code.userId, code.publicKey);
      await identities.setVerified(code.userId, verified: true);
      trust = CodeTrust.verified;
    } else if (_equal(known.publicKey, code.publicKey)) {
      await identities.setVerified(code.userId, verified: true);
      trust = CodeTrust.verified;
    } else if (known.pendingKey != null &&
        _equal(known.pendingKey!, code.publicKey)) {
      await identities.acceptPending(code.userId);
      await identities.setVerified(code.userId, verified: true);
      trust = CodeTrust.changeAccepted;
    } else {
      log('Scanned code for ${code.userId} has a different key');
      return const CodeResult(CodeTrust.mismatch);
    }

    await ensurePeer(code.userId, code.name);
    return CodeResult(trust, connected: await _connect(code));
  }

  /// Tries each address in turn until the right device answers.
  Future<bool> _connect(ContactCode code) async {
    if (isConnected(code.userId)) return true;
    for (final host in code.hosts) {
      try {
        final id = await connect(host, code.port);
        if (id == code.userId) return true;
        log('$host:${code.port} is $id, not ${code.userId}');
      } catch (e) {
        log('Connecting to $host:${code.port} failed: $e');
      }
    }
    return false;
  }
}

bool _equal(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
