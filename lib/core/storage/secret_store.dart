import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive_ce/hive.dart';

/// A small key-value store for secrets.
abstract interface class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// The platform keystore: Keychain on iOS and macOS, Android Keystore,
/// DPAPI on Windows, the Secret Service (GNOME Keyring, KWallet) on Linux.
class PlatformSecretStore implements SecretStore {
  const PlatformSecretStore();

  static const _storage = FlutterSecureStorage(
    // The legacy macOS keychain: no keychain-sharing entitlement or
    // provisioning profile needed, so builds run on any Mac.
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
    // Only on this device, never in backups or on a restored phone:
    // a restored copy must not claim to be this device.
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);

  /// Whether a keystore exists here at all (all mobile and desktop
  /// platforms; a Linux machine may still lack a running keyring, which
  /// shows up as errors).
  static bool get supported =>
      Platform.isAndroid ||
      Platform.isIOS ||
      Platform.isMacOS ||
      Platform.isWindows ||
      Platform.isLinux;
}

/// Secrets kept in a Hive box: the app's private folder, not encrypted.
/// Only the fallback when no keystore works.
class BoxSecretStore implements SecretStore {
  const BoxSecretStore(this.box);

  final Box<dynamic> box;

  @override
  Future<String?> read(String key) async => box.get(key) as String?;

  @override
  Future<void> write(String key, String value) => box.put(key, value);

  /// Deletes and compacts: Hive appends a "deleted" record, and the old
  /// record, secret included, stays in the file until it is rewritten.
  @override
  Future<void> delete(String key) async {
    await box.delete(key);
    await box.compact();
  }
}
