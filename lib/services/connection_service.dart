import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:permission_handler/permission_handler.dart';

class ConnectionService {
  static const MethodChannel _channel =
      MethodChannel('airchat/connection');

  static const EventChannel _discoveryChannel =
      EventChannel('airchat/discoveryEvents');

  static const EventChannel _messageChannel =
      EventChannel('airchat/messageEvents');

  static const EventChannel _connectionChannel =
      EventChannel('airchat/connectionEvents');

  static const EventChannel _fileChannel =
      EventChannel('airchat/fileEvents');

  static const EventChannel _fileProgressChannel =
      EventChannel('airchat/fileTransferProgressEvents');

  // ============================================================
  // EVENT STREAMS
  // ============================================================

  static Stream<Map<String, dynamic>> get discoveredDevicesStream {
    if (kIsWeb) {
      return const Stream.empty();
    }

    return _discoveryChannel
        .receiveBroadcastStream()
        .map((event) => Map<String, dynamic>.from(event));
  }

  static Stream<Map<String, dynamic>> get messageEventsStream {
    if (kIsWeb) {
      return const Stream.empty();
    }

    return _messageChannel
        .receiveBroadcastStream()
        .map((event) => Map<String, dynamic>.from(event));
  }

  static Stream<Map<String, dynamic>> get connectionEventsStream {
    if (kIsWeb) {
      return const Stream.empty();
    }

    return _connectionChannel
        .receiveBroadcastStream()
        .map((event) => Map<String, dynamic>.from(event));
  }

  static Stream<Map<String, dynamic>> get fileEventsStream {
    if (kIsWeb) {
      return const Stream.empty();
    }

    return _fileChannel
        .receiveBroadcastStream()
        .map((event) => Map<String, dynamic>.from(event));
  }

  static Stream<Map<String, dynamic>> get fileTransferProgressStream {
    if (kIsWeb) {
      return const Stream.empty();
    }

    return _fileProgressChannel
        .receiveBroadcastStream()
        .map((event) => Map<String, dynamic>.from(event));
  }

  // ============================================================
  // PERMISSION
  // ============================================================

  static bool _isRequestingPermission = false;

  static Future<void> _ensurePermissions() async {
    // Location permission is not required/requested on Web.
    if (kIsWeb) {
      return;
    }

    if (_isRequestingPermission) return;

    try {
      _isRequestingPermission = true;

      final status = await Permission.locationWhenInUse.status;

      if (!status.isGranted) {
        final result =
            await Permission.locationWhenInUse.request();

        if (!result.isGranted) {
          throw Exception(
            'Location permission is required for device discovery.',
          );
        }
      }
    } catch (e) {
      if (kDebugMode) {
        print('Error requesting permissions: $e');
      }

      throw Exception(
        'Failed to request necessary permissions.',
      );
    } finally {
      _isRequestingPermission = false;
    }
  }

  // ============================================================
  // DISCOVERY
  // ============================================================

  static Future<void> startDiscovery() async {
    // Native discovery is not available on Web.
    if (kIsWeb) {
      if (kDebugMode) {
        print('Discovery is not supported on Web.');
      }
      return;
    }

    await _ensurePermissions();

    final settingsBox = Hive.box('settings');

    final userId = settingsBox.get('userId');

    final displayName = settingsBox.get(
      'displayName',
      defaultValue: 'AirChatUser',
    );

    await _channel.invokeMethod(
      'startDiscovery',
      {
        'userId': userId,
        'name': displayName,
      },
    );
  }

  static Future<void> stopDiscovery() async {
    if (kIsWeb) {
      return;
    }

    await _channel.invokeMethod('stopDiscovery');
  }

  // ============================================================
  // ADVERTISING
  // ============================================================

  static Future<void> startAdvertising() async {
    if (kIsWeb) {
      if (kDebugMode) {
        print('Advertising is not supported on Web.');
      }
      return;
    }

    await _ensurePermissions();

    final settingsBox = Hive.box('settings');

    final userId = settingsBox.get('userId');

    final displayName = settingsBox.get(
      'displayName',
      defaultValue: 'AirChatUser',
    );

    final endpointInfo = jsonEncode({
      'name': displayName,
      'userId': userId,
    });

    await _channel.invokeMethod(
      'startAdvertising',
      {
        'endpointInfo': endpointInfo,
      },
    );
  }

  static Future<void> stopAdvertising() async {
    if (kIsWeb) {
      return;
    }

    await _channel.invokeMethod('stopAdvertising');
  }

  // ============================================================
  // CONNECTION
  // ============================================================

  static Future<void> connectToDevice(String userId) async {
    if (kIsWeb) {
      if (kDebugMode) {
        print('Device connection is not supported on Web.');
      }
      return;
    }

    await _channel.invokeMethod(
      'connectToDevice',
      {
        'userId': userId,
      },
    );
  }

  // ============================================================
  // SEND MESSAGE
  // ============================================================

  static Future<int> sendMessage(
    String userId,
    String message,
  ) async {
    if (kIsWeb) {
      if (kDebugMode) {
        print('Sending messages is not supported on Web.');
      }
      return 0;
    }

    final result = await _channel.invokeMethod(
      'sendMessage',
      {
        'userId': userId,
        'message': message,
      },
    );

    return result as int;
  }

  // ============================================================
  // SEND FILE
  // ============================================================

  static Future<int> sendFile(
    String userId,
    String filePath,
    String fileName,
  ) async {
    if (kIsWeb) {
      if (kDebugMode) {
        print('Sending files is not supported on Web.');
      }
      return 0;
    }

    final result = await _channel.invokeMethod(
      'sendFile',
      {
        'userId': userId,
        'filePath': filePath,
        'fileName': fileName,
      },
    );

    return result as int;
  }

  // ============================================================
  // ENDPOINT ID
  // ============================================================

  static Future<String?> getEndpointIdForUserId(
    String userId,
  ) async {
    if (kIsWeb) {
      return null;
    }

    final result = await _channel.invokeMethod(
      'getEndpointIdForUserId',
      {
        'userId': userId,
      },
    );

    return result as String?;
  }

  // ============================================================
  // GET CONNECTED USERS
  // ============================================================

  static Future<List<Map<String, dynamic>>>
      getConnectedUsers() async {
    // Native connection service is not available on Web.
    if (kIsWeb) {
      return [];
    }

    try {
      final result =
          await _channel.invokeMethod('getConnectedUsers');

      if (kDebugMode) {
        print('Connected users: $result');
      }

      if (result != null) {
        return List<Map<String, dynamic>>.from(
          (result as List).map(
            (e) => Map<String, dynamic>.from(e as Map),
          ),
        );
      }

      return [];
    } catch (e) {
      if (kDebugMode) {
        print('Error getting connected users: $e');
      }

      return [];
    }
  }

  // ============================================================
  // GET DISCOVERED USERS
  // ============================================================

  static Future<List<Map<String, dynamic>>>
      getDiscoveredUsers() async {
    // Native discovery service is not available on Web.
    if (kIsWeb) {
      return [];
    }

    try {
      final result =
          await _channel.invokeMethod('getDiscoveredUsers');

      if (kDebugMode) {
        print('Discovered users: $result');
      }

      if (result != null) {
        return List<Map<String, dynamic>>.from(
          (result as List).map(
            (e) => Map<String, dynamic>.from(e as Map),
          ),
        );
      }

      return [];
    } catch (e) {
      if (kDebugMode) {
        print('Error getting discovered users: $e');
      }

      return [];
    }
  }
}