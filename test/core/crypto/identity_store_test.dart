import 'dart:convert';

import 'package:airchat/core/crypto/device_identity.dart';
import 'package:airchat/core/crypto/identity_store.dart';
import 'package:airchat/core/storage/secret_store.dart';
import 'package:flutter_test/flutter_test.dart';

class MemoryStore implements SecretStore {
  final values = <String, String>{};

  /// Simulates a missing keyring.
  bool broken = false;

  /// Simulates a keystore that accepts writes but doesn't keep them.
  bool forgetful = false;

  void _check() {
    if (broken) throw StateError('no keyring');
  }

  @override
  Future<String?> read(String key) async {
    _check();
    return values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    _check();
    if (!forgetful) values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _check();
    values.remove(key);
  }
}

void main() {
  late MemoryStore keystore;
  late MemoryStore settings;

  IdentityStore store() => IdentityStore(secure: keystore, fallback: settings);

  Future<String> seedOf(DeviceIdentity id) async => base64Encode(await id.seed);

  setUp(() {
    keystore = MemoryStore();
    settings = MemoryStore();
  });

  test('first start: a new key, in the keystore only', () async {
    final s = store();
    final id = await s.load();
    expect(keystore.values[IdentityStore.key], await seedOf(id));
    expect(settings.values, isEmpty);
    expect(s.location, IdentityLocation.keystore);
  });

  test('the same key on every start', () async {
    final first = await store().load();
    final second = await store().load();
    expect(second.publicKey, first.publicKey);
  });

  test(
    'a key from an older build moves out of the settings, unchanged',
    () async {
      final old = await DeviceIdentity.generate();
      settings.values[IdentityStore.key] = await seedOf(old);

      final s = store();
      final id = await s.load();
      expect(id.publicKey, old.publicKey);
      expect(keystore.values[IdentityStore.key], await seedOf(old));
      expect(settings.values, isEmpty);
      expect(s.location, IdentityLocation.keystore);
    },
  );

  test('a copy left by an interrupted move is removed', () async {
    final id = await DeviceIdentity.generate();
    keystore.values[IdentityStore.key] = await seedOf(id);
    settings.values[IdentityStore.key] = await seedOf(id);
    expect((await store().load()).publicKey, id.publicKey);
    expect(settings.values, isEmpty);
  });

  test('no keyring: the settings keep the key, the identity stays', () async {
    final old = await DeviceIdentity.generate();
    settings.values[IdentityStore.key] = await seedOf(old);
    keystore.broken = true;

    final s = store();
    expect((await s.load()).publicKey, old.publicKey);
    expect(settings.values[IdentityStore.key], await seedOf(old));
    expect(s.location, IdentityLocation.settingsFile);
  });

  test('no keyring on first start: a new key in the settings', () async {
    keystore.broken = true;
    final s = store();
    final id = await s.load();
    expect(settings.values[IdentityStore.key], await seedOf(id));
    expect((await store().load()).publicKey, id.publicKey);
  });

  test('a keystore that drops writes is not trusted with the key', () async {
    final old = await DeviceIdentity.generate();
    settings.values[IdentityStore.key] = await seedOf(old);
    keystore.forgetful = true;

    final s = store();
    expect((await s.load()).publicKey, old.publicKey);
    // Not deleted from the settings: it would have been lost.
    expect(settings.values[IdentityStore.key], await seedOf(old));
    expect(s.location, IdentityLocation.settingsFile);
  });

  test('a corrupt keystore entry falls back to the settings copy', () async {
    final old = await DeviceIdentity.generate();
    keystore.values[IdentityStore.key] = 'not base64!';
    settings.values[IdentityStore.key] = await seedOf(old);
    expect((await store().load()).publicKey, old.publicKey);
    expect(keystore.values[IdentityStore.key], await seedOf(old));
  });
}
