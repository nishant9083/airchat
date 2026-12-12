import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

/// Logs to the Dart developer log (DevTools) and, in debug builds, also to
/// the console, so messages show up in `adb logcat` and `flutter logs`
/// while testing on a device.
void log(String message, {Object? error, StackTrace? stackTrace}) {
  developer.log(message, name: 'airchat', error: error, stackTrace: stackTrace);
  if (kDebugMode) {
    debugPrint('[airchat] $message${error == null ? '' : ' ($error)'}');
  }
}
