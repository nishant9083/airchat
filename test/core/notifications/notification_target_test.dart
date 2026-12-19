import 'package:airchat/core/notifications/notification_util.dart';
import 'package:airchat/core/notifications/windows_toast_activator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('NotificationTarget', () {
    test('chat and call payloads round-trip', () {
      for (final t in [
        const NotificationTarget.chat('peer-1'),
        const NotificationTarget.call('peer-2'),
        // Peer ids can contain "=" (base64 keys): only the first one splits.
        const NotificationTarget.chat('a=b'),
      ]) {
        expect(NotificationTarget.parse(t.payload), t);
      }
    });

    test('no or unknown payload just opens the app', () {
      for (final p in [null, '', 'chat=', '=x', 'share=/tmp/f', 'garbage']) {
        expect(
          NotificationTarget.parse(p),
          const NotificationTarget.open(),
          reason: '$p',
        );
      }
      expect(const NotificationTarget.open().payload, isNull);
    });

    test('taps wait until taken, oldest first', () {
      NotificationUtil.addTap(const NotificationTarget.chat('a'));
      NotificationUtil.addTap(const NotificationTarget.call('b'));
      expect(NotificationUtil.nextTap(), const NotificationTarget.chat('a'));
      expect(NotificationUtil.nextTap(), const NotificationTarget.call('b'));
      expect(NotificationUtil.nextTap(), isNull);
    });
  });

  group('WindowsToastActivator', () {
    test('starts the executable with the MSIX activation argument', () {
      expect(
        WindowsToastActivator.commandLine(r'C:\Apps\AirChat 1.1\airchat.exe'),
        r'"C:\Apps\AirChat 1.1\airchat.exe" ----AppNotificationActivationServer',
      );
    });

    test('MSIX installs are recognised and skipped', () {
      expect(
        WindowsToastActivator.isPackaged(
          r'C:\Program Files\WindowsApps\com.airchat.app_1.1.0.0_x64__abc\airchat.exe',
        ),
        isTrue,
      );
      expect(
        WindowsToastActivator.isPackaged(r'C:\Users\me\Downloads\airchat.exe'),
        isFalse,
      );
    });
  });
}
