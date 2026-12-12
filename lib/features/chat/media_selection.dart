import 'dart:developer';
import 'dart:io';

import 'package:airchat/core/storage/storage_paths.dart';
import 'package:airchat/core/utils/file_names.dart';
import 'package:airchat/data/models/chat_message.dart';
import 'package:airchat/data/models/chat_user.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:file_picker/file_picker.dart';
import 'package:hive_ce/hive.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// Signature shared by every attachment picker, so chat screens can call them
/// interchangeably.
typedef AttachmentPicker =
    Future<void> Function(
      Box<ChatUser> userBox,
      String userId,
      void Function() scrollToBottom,
      void Function(String message) showSnackbar,
    );

Future<void> pickImage(
  Box<ChatUser> userBox,
  String userId,
  void Function() scrollToBottom,
  void Function(String message) showSnackbar,
) => _guard('pick image', showSnackbar, () async {
  final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
  if (picked == null) return;
  await _attachAndSend(
    userBox,
    userId,
    scrollToBottom,
    sourcePath: picked.path,
    name: picked.name,
    type: 'image',
  );
});

Future<void> pickVideo(
  Box<ChatUser> userBox,
  String userId,
  void Function() scrollToBottom,
  void Function(String message) showSnackbar,
) => _guard('pick video', showSnackbar, () async {
  final picked = await ImagePicker().pickVideo(source: ImageSource.gallery);
  if (picked == null) return;
  await _attachAndSend(
    userBox,
    userId,
    scrollToBottom,
    sourcePath: picked.path,
    name: picked.name,
    type: 'video',
  );
});

Future<void> openCamera(
  Box<ChatUser> userBox,
  String userId,
  void Function() scrollToBottom,
  void Function(String message) showSnackbar,
) => _guard('open camera', showSnackbar, () async {
  final picked = await ImagePicker().pickImage(source: ImageSource.camera);
  if (picked == null) return;
  await _attachAndSend(
    userBox,
    userId,
    scrollToBottom,
    sourcePath: picked.path,
    name: picked.name,
    type: 'image',
  );
});

/// Picks any file, or audio only when [type] is `'audio'`.
Future<void> pickFile(
  String type,
  Box<ChatUser> userBox,
  String userId,
  void Function() scrollToBottom,
  void Function(String message) showSnackbar,
) => _guard('pick file', showSnackbar, () async {
  final files = await FilePicker.pickFiles(
    type: type == 'audio' ? FileType.audio : FileType.any,
  );
  if (files.isEmpty) return;
  final file = files.single;
  final path = file.path;
  if (path == null) {
    showSnackbar('This file cannot be read from its location');
    return;
  }
  await _attachAndSend(
    userBox,
    userId,
    scrollToBottom,
    sourcePath: path,
    name: file.name,
    type: type,
  );
});

Future<void> _guard(
  String action,
  void Function(String message) showSnackbar,
  Future<void> Function() body,
) async {
  try {
    await body();
  } catch (e, st) {
    log('Failed to $action', error: e, stackTrace: st);
    showSnackbar('Failed to $action: $e');
  }
}

/// Copies the picked file into the app's `sent` folder, records a pending
/// message, then starts the transfer.
Future<void> _attachAndSend(
  Box<ChatUser> userBox,
  String userId,
  void Function() scrollToBottom, {
  required String sourcePath,
  required String name,
  required String type,
}) async {
  final user = userBox.get(userId);
  if (user == null) return;

  final id = DateTime.now().toIso8601String();
  final sentDir = p.join(await getReceivedFilesDir(), 'sent');
  await Directory(sentDir).create(recursive: true);
  final copiedPath = await uniqueFilePath(sentDir, name);
  await File(sourcePath).copy(copiedPath);

  final ext = p.extension(name).replaceFirst('.', '').toLowerCase();
  final mimeGroup = switch (type) {
    'image' => 'image',
    'video' => 'video',
    'audio' => 'audio',
    _ => 'application',
  };

  final message = ChatMessage(
    id: id,
    senderId: 'me',
    text: '',
    timestamp: DateTime.now(),
    isMe: true,
    isRead: true,
    type: type,
    fileName: p.basename(copiedPath),
    filePath: copiedPath,
    mimeType: ext.isEmpty ? null : '$mimeGroup/$ext',
    transferProgress: 0,
    status: 3,
  );
  user.messages.add(message);
  await user.save();
  WidgetsBinding.instance.addPostFrameCallback((_) => scrollToBottom());
  try {
    await ConnectionService.sendFile(
      id,
      userId,
      copiedPath,
      p.basename(copiedPath),
    );
  } catch (_) {
    message
      ..status = 2
      ..transferProgress = null;
    await user.save();
    rethrow;
  }
}
