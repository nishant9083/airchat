import 'package:airchat/app/android/background.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('airchat/app-test');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <String>[];

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return true;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('Android moves the app to the background', () async {
    await moveAppToBackground(channel: channel, android: true);
    expect(calls, ['moveToBack']);
  });

  test('other platforms do nothing', () async {
    await moveAppToBackground(channel: channel, android: false);
    expect(calls, isEmpty);
  });

  test('a platform error is not thrown on', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'x'),
    );
    await moveAppToBackground(channel: channel, android: true);
  });
}
