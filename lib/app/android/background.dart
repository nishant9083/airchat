import 'dart:io';

import 'package:airchat/core/logging/log.dart';
import 'package:flutter/services.dart';

/// Sends the app to the background, like the Home button: Back on the home
/// screen does this on Android, so AirChat keeps running and stays
/// reachable instead of closing. Swiping it away from recent apps quits.
/// Does nothing on other platforms.
Future<void> moveAppToBackground({
  MethodChannel channel = const MethodChannel('airchat/app'),
  bool? android,
}) async {
  if (!(android ?? Platform.isAndroid)) return;
  try {
    await channel.invokeMethod<bool>('moveToBack');
  } on PlatformException catch (e) {
    log('Moving to the background failed: $e');
  } on MissingPluginException {
    // Not on a device (tests).
  }
}
