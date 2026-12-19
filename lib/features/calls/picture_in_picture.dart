import 'dart:io';

import 'package:airchat/core/logging/log.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:material_ui/material_ui.dart';

/// Picture-in-picture for video calls (Android 8+): while the video call
/// screen is open, leaving the app (Home, recents, a notification) keeps
/// the call in a small floating window, like WhatsApp. The native side is
/// in MainActivity.kt (`airchat/pip`).
///
/// Elsewhere this does nothing: iOS needs a separate video-call
/// picture-in-picture controller, and desktop has the floating call window.
class PictureInPicture extends ChangeNotifier {
  PictureInPicture({MethodChannel? channel, bool? android})
    : _channel = channel ?? const MethodChannel('airchat/pip'),
      _android = android ?? Platform.isAndroid {
    if (_android) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'changed') {
          _active = call.arguments == true;
          notifyListeners();
        }
      });
    }
  }

  final MethodChannel _channel;
  final bool _android;

  bool _active = false;
  bool _supported = false;
  bool _allowed = false;

  /// The app is showing as a picture-in-picture window now.
  bool get active => _active;

  /// The device can show picture-in-picture (known after [allow]).
  bool get supported => _supported;

  /// Lets leaving the app enter picture-in-picture (true while the video
  /// call screen is open), or stops it.
  Future<void> allow(bool allowed) async {
    if (!_android || allowed == _allowed) return;
    _allowed = allowed;
    try {
      final supported =
          await _channel.invokeMethod<bool>('setAllowed', {
            'allowed': allowed,
          }) ??
          false;
      if (supported != _supported) {
        _supported = supported;
        notifyListeners();
      }
    } on PlatformException catch (e) {
      log('Picture-in-picture not available: $e');
    } on MissingPluginException {
      // Not on a device (tests).
    }
  }

  /// Enters picture-in-picture now (the button on the call screen).
  Future<void> enter() async {
    if (!_android) return;
    try {
      await _channel.invokeMethod<bool>('enter');
    } on PlatformException catch (e) {
      log('Picture-in-picture not entered: $e');
    } on MissingPluginException {
      // Not on a device.
    }
  }
}

final pictureInPictureProvider = ChangeNotifierProvider<PictureInPicture>(
  (ref) => PictureInPicture(),
);
