import 'dart:ffi';
import 'dart:io';

import 'package:airchat/core/logging/log.dart';
import 'package:ffi/ffi.dart';

/// Lets a click on an AirChat notification start AirChat when it isn't
/// running (Windows, zip builds).
///
/// Windows hands a toast click to the COM class named by the app's
/// `CustomActivator` (the notifications plugin registers that, and the
/// class itself while the app runs). With nothing running, Windows starts
/// the program registered under
/// `HKCU\Software\Classes\CLSID\{guid}\LocalServer32`, which the plugin does
/// not write. This writes it, pointing at the running executable, on every
/// start (so it follows the app if its folder moves).
///
/// MSIX installs skip it: their manifest declares the activator
/// (`msix_config.toast_activator`) and the registry of a packaged app is
/// virtualised.
abstract final class WindowsToastActivator {
  /// The argument Windows passes when it starts AirChat for a click; the
  /// same as the MSIX manifest's (the `msix` package's default). The app
  /// ignores it: the click itself arrives through the notifications plugin.
  static const launchArgument = '----AppNotificationActivationServer';

  static void register(String guid) {
    if (!Platform.isWindows) return;
    final exe = Platform.resolvedExecutable;
    if (isPackaged(exe)) return;
    final error = _setString(
      r'Software\Classes\CLSID\{' + guid + r'}\LocalServer32',
      commandLine(exe),
    );
    if (error != 0) {
      log('Registering the notification activator failed: error $error');
    }
  }

  /// The program Windows starts for a click.
  static String commandLine(String exe) => '"$exe" $launchArgument';

  /// Whether [exe] runs from an MSIX install.
  static bool isPackaged(String exe) =>
      exe.toLowerCase().contains(r'\windowsapps\');

  /// `HKEY_CURRENT_USER`: `(HKEY)(LONG)0x80000001`, sign-extended on 64-bit.
  static const _hkeyCurrentUser = -0x7fffffff;
  static const _regSz = 1;

  /// Sets the default value of [subKey] (created if missing) under
  /// HKEY_CURRENT_USER; returns the Win32 error code (0 = success).
  static int _setString(String subKey, String value) {
    final regSetKeyValue = DynamicLibrary.open('advapi32.dll')
        .lookupFunction<
          Int32 Function(
            IntPtr,
            Pointer<Utf16>,
            Pointer<Utf16>,
            Uint32,
            Pointer<Void>,
            Uint32,
          ),
          int Function(
            int,
            Pointer<Utf16>,
            Pointer<Utf16>,
            int,
            Pointer<Void>,
            int,
          )
        >('RegSetKeyValueW');
    return using((arena) {
      final key = subKey.toNativeUtf16(allocator: arena);
      final data = value.toNativeUtf16(allocator: arena);
      return regSetKeyValue(
        _hkeyCurrentUser,
        key,
        nullptr,
        _regSz,
        data.cast(),
        (value.length + 1) * 2,
      );
    });
  }
}
