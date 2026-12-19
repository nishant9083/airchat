import 'package:flutter_riverpod/legacy.dart';
import 'package:material_ui/material_ui.dart';

/// Chats that something outside the home screen asks it to open (a tapped
/// notification). The home screen opens them its own way: beside the list
/// on wide windows, as a page otherwise.
///
/// A request made before the home screen is built waits until it is.
class OpenChatRequests extends ChangeNotifier {
  String? _pending;

  /// Asks the home screen to open the chat with [peerId].
  void open(String peerId) {
    _pending = peerId;
    notifyListeners();
  }

  /// The chat to open, if one was asked for; clears the request.
  String? take() {
    final peerId = _pending;
    _pending = null;
    return peerId;
  }
}

final openChatRequestsProvider = ChangeNotifierProvider<OpenChatRequests>(
  (ref) => OpenChatRequests(),
);
