import 'dart:convert';

import 'package:airchat/core/crypto/device_identity.dart';
import 'package:airchat/core/logging/log.dart';
import 'package:airchat/core/storage/hive_boxes.dart';
import 'package:airchat/core/storage/secret_store.dart';

/// Where this install's identity key lives.
enum IdentityLocation {
  /// The platform keystore.
  keystore,

  /// The settings file, because the keystore failed (for example a Linux
  /// desktop without a running keyring).
  settingsFile,
}

/// Loads and keeps this install's identity key ([DeviceIdentity]).
///
/// The seed goes in the platform keystore. Earlier builds kept it in the
/// settings file; on first start it is moved (copied, read back, then
/// deleted from the file), so the device keeps its identity and peers
/// don't see a key change. If the keystore fails the file is used, so a
/// broken keyring never makes the device look like a different one.
class IdentityStore {
  IdentityStore({required this.secure, required this.fallback});

  final SecretStore secure;
  final SecretStore fallback;

  /// The same name in both stores, so the old settings entry is found.
  static const key = SettingsKeys.identitySeed;

  IdentityLocation? _location;

  /// Where the key was kept after [load]; for the troubleshooter and docs.
  IdentityLocation? get location => _location;

  Future<DeviceIdentity> load() async {
    String? fromKeystore;
    var keystoreWorks = true;
    try {
      fromKeystore = await secure.read(key);
    } catch (e) {
      keystoreWorks = false;
      log('Keystore unavailable, identity key stays in the settings: $e');
    }

    final fromKeystoreIdentity = await _parse(fromKeystore);
    if (fromKeystoreIdentity != null) {
      _location = IdentityLocation.keystore;
      // A copy left by an interrupted move: remove it.
      if (await fallback.read(key) != null) await fallback.delete(key);
      return fromKeystoreIdentity;
    }

    final legacy = await _parse(await fallback.read(key));
    final identity = legacy ?? await DeviceIdentity.generate();
    final seed = base64Encode(await identity.seed);

    if (keystoreWorks && await _storeInKeystore(seed)) {
      if (legacy != null) await fallback.delete(key);
      _location = IdentityLocation.keystore;
    } else {
      if (legacy == null) await fallback.write(key, seed);
      _location = IdentityLocation.settingsFile;
    }
    return identity;
  }

  /// Writes and reads back; false if the keystore didn't keep it.
  Future<bool> _storeInKeystore(String seed) async {
    try {
      await secure.write(key, seed);
      return await secure.read(key) == seed;
    } catch (e) {
      log('Saving the identity key in the keystore failed: $e');
      return false;
    }
  }

  static Future<DeviceIdentity?> _parse(String? stored) async {
    if (stored == null) return null;
    try {
      return await DeviceIdentity.fromSeed(base64Decode(stored));
    } on FormatException catch (e) {
      log('Stored identity key is invalid: $e');
      return null;
    } on ArgumentError catch (e) {
      log('Stored identity key is invalid: $e');
      return null;
    }
  }
}
