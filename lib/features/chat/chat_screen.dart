import 'package:airchat/features/chat/chat_view.dart';
import 'package:material_ui/material_ui.dart';

/// A conversation as its own page: phones, and any window too narrow for
/// the two-pane home screen. See [ChatView].
class ChatScreen extends StatelessWidget {
  const ChatScreen({super.key, required this.peerId});

  final String peerId;

  @override
  Widget build(BuildContext context) => ChatView(peerId: peerId);
}
