import 'package:airchat/data/db/app_database.dart';
import 'package:material_ui/material_ui.dart';

/// How a logged call (a `MessageKind.call` row) is described, so the chat,
/// the chat list and the Calls tab all say the same thing.
extension CallLogText on MessageRow {
  /// Not answered: missed when it came in, "no answer" when we called.
  bool get callMissed => callDuration == null || callDuration!.isEmpty;

  /// "Voice call" / "Video call".
  String get callKindLabel => callVideo ? 'Video call' : 'Voice call';

  /// The type of call, for icons and calling back.
  IconData get callKindIcon =>
      callVideo ? Icons.videocam_outlined : Icons.call_outlined;

  /// "Missed voice call", "Video call", …: the call's title.
  String get callTitle => callMissed && !outgoing
      ? 'Missed ${callKindLabel.toLowerCase()}'
      : callKindLabel;

  /// "No answer", "Missed", or the length (`01:05`).
  String get callDetail =>
      callMissed ? (outgoing ? 'No answer' : 'Missed') : callDuration!;

  /// Direction arrow (missed calls get their own icon).
  IconData get callDirectionIcon => callMissed && !outgoing
      ? Icons.call_missed
      : outgoing
      ? Icons.call_made
      : Icons.call_received;

  /// One line for the chat list: "Missed video call", "Voice call · 01:05",
  /// "Video call · No answer".
  String get callPreview =>
      callMissed && !outgoing ? callTitle : '$callKindLabel · $callDetail';
}
