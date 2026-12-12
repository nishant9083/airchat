import 'package:airchat/core/crypto/device_identity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a restored identity has the same key and signs verifiably', () async {
    final id = await DeviceIdentity.generate();
    final restored = await DeviceIdentity.fromSeed(await id.seed);
    expect(restored.publicKey, id.publicKey);

    final sig = await restored.sign([1, 2, 3]);
    expect(
      await DeviceIdentity.verify(
        [1, 2, 3],
        signature: sig,
        publicKey: id.publicKey,
      ),
      isTrue,
    );
    expect(
      await DeviceIdentity.verify(
        [1, 2, 4],
        signature: sig,
        publicKey: id.publicKey,
      ),
      isFalse,
    );
    final other = await DeviceIdentity.generate();
    expect(
      await DeviceIdentity.verify(
        [1, 2, 3],
        signature: sig,
        publicKey: other.publicKey,
      ),
      isFalse,
    );
  });

  test('malformed keys and seeds are rejected', () async {
    expect(
      await DeviceIdentity.verify([1], signature: [0], publicKey: [0]),
      isFalse,
    );
    expect(() => DeviceIdentity.fromSeed([1, 2]), throwsFormatException);
  });

  test(
    'safety number is the same on both sides and changes with a key',
    () async {
      final a = await DeviceIdentity.generate();
      final b = await DeviceIdentity.generate();
      final c = await DeviceIdentity.generate();
      final ab = await safetyNumber(a.publicKey, b.publicKey);
      expect(await safetyNumber(b.publicKey, a.publicKey), ab);
      expect(await safetyNumber(a.publicKey, c.publicKey), isNot(ab));
      expect(ab, matches(RegExp(r'^(\d{5} ){11}\d{5}$')));
    },
  );
}
