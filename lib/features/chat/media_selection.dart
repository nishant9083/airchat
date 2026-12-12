import 'dart:developer';

import 'package:airchat/data/chat_service.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';

/// Signature shared by the image, video and camera pickers, so chat screens
/// can call them interchangeably.
typedef AttachmentPicker =
    Future<void> Function(
      ChatService chat,
      String peerId,
      void Function(String message) showSnackbar,
    );

Future<void> pickImage(
  ChatService chat,
  String peerId,
  void Function(String message) showSnackbar,
) => _guard('pick image', showSnackbar, () async {
  final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
  if (picked == null) return;
  await chat.sendAttachment(
    peerId,
    sourcePath: picked.path,
    name: picked.name,
    kind: MessageKind.image,
  );
});

Future<void> pickVideo(
  ChatService chat,
  String peerId,
  void Function(String message) showSnackbar,
) => _guard('pick video', showSnackbar, () async {
  final picked = await ImagePicker().pickVideo(source: ImageSource.gallery);
  if (picked == null) return;
  await chat.sendAttachment(
    peerId,
    sourcePath: picked.path,
    name: picked.name,
    kind: MessageKind.video,
  );
});

Future<void> openCamera(
  ChatService chat,
  String peerId,
  void Function(String message) showSnackbar,
) => _guard('open camera', showSnackbar, () async {
  final picked = await ImagePicker().pickImage(source: ImageSource.camera);
  if (picked == null) return;
  await chat.sendAttachment(
    peerId,
    sourcePath: picked.path,
    name: picked.name,
    kind: MessageKind.image,
  );
});

/// Picks any file, or audio only when [kind] is [MessageKind.audio].
Future<void> pickFile(
  MessageKind kind,
  ChatService chat,
  String peerId,
  void Function(String message) showSnackbar,
) => _guard('pick file', showSnackbar, () async {
  final files = await FilePicker.pickFiles(
    type: kind == MessageKind.audio ? FileType.audio : FileType.any,
  );
  if (files.isEmpty) return;
  final file = files.single;
  final path = file.path;
  if (path == null) {
    showSnackbar('This file cannot be read from its location');
    return;
  }
  await chat.sendAttachment(
    peerId,
    sourcePath: path,
    name: file.name,
    kind: kind,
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
