import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// The folder AirChat keeps files in; media goes in its `Media/` folders
/// (see `media_folders.dart`).
///
/// - Android: `Android/media/com.airchat.app/AirChat` on shared storage,
///   which the gallery indexes and the user can reach with a file manager;
///   no storage permission is needed for it.
/// - iPhone: the app's Documents folder, shown in the Files app.
/// - Desktop: `airchat` in the home folder.
Future<String> getAirChatFilesDir() async {
  final String path;
  if (Platform.isAndroid) {
    path = '/storage/emulated/0/Android/media/com.airchat.app/AirChat';
  } else if (Platform.isIOS) {
    path = (await getApplicationDocumentsDirectory()).path;
  } else {
    final home =
        Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        '.';
    path = p.join(home, 'airchat');
  }
  await Directory(path).create(recursive: true);
  return path;
}
