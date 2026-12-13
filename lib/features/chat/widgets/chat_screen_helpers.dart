import 'dart:io';

import 'package:airchat/app/theme/chat_colors.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/shared/media/audio_player.dart';
import 'package:airchat/shared/media/video_viewer.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:material_ui/material_ui.dart';

Widget getFileIcon(String? fileName) {
  if (fileName == null) {
    return Icon(Icons.insert_drive_file, color: Colors.blue[800]);
  }
  final extension = fileName.split('.').last.toLowerCase();
  switch (extension) {
    case 'pdf':
      return Icon(Icons.picture_as_pdf, color: Colors.red[700]);
    case 'doc':
    case 'docx':
      return Icon(Icons.description, color: Colors.blue[800]);
    case 'xls':
    case 'xlsx':
      return Icon(Icons.table_chart, color: Colors.green[700]);
    case 'ppt':
    case 'pptx':
      return Icon(Icons.slideshow, color: Colors.orange[700]);
    case 'txt':
      return Icon(Icons.article, color: Colors.blue[600]);
    case 'zip':
    case 'rar':
    case '7z':
      return Icon(Icons.archive, color: Colors.amber[700]);
    case 'mp3':
    case 'wav':
    case 'aac':
      return Icon(Icons.audio_file, color: Colors.purple[600]);
    default:
      return Icon(Icons.insert_drive_file, color: Colors.blue[800]);
  }
}

String getFileType(String? fileName) {
  if (fileName == null) return 'Unknown';
  final extension = fileName.split('.').last.toLowerCase();
  switch (extension) {
    case 'bin':
      return 'BIN';
    case 'pdf':
      return 'PDF';
    case 'doc':
    case 'docx':
      return 'Word';
    case 'xls':
    case 'xlsx':
      return 'Excel';
    case 'ppt':
    case 'pptx':
      return 'PowerPoint';
    case 'txt':
      return 'Txt';
    case 'zip':
    case 'rar':
    case '7z':
      return 'Archive';
    case 'mp3':
      return 'MP3';
    case 'wav':
      return 'WAV';
    case 'aac':
      return 'AAC';
    case 'jpg':
    case 'jpeg':
    case 'png':
      return 'Image';
    case 'mp4':
    case 'mkv':
    case 'mov':
      return 'Video';
    default:
      return extension.toUpperCase();
  }
}

String formatFileSize(String? filePath) {
  if (filePath == null || !File(filePath).existsSync()) return '';
  final bytes = File(filePath).lengthSync();
  if (bytes < 1024) {
    return '$bytes B';
  } else if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  } else if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  } else {
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
}

/// Whether an attachment can be opened: sent by us, or fully received.
bool isAttachmentReady(MessageRow msg) =>
    msg.outgoing || msg.transferState == TransferState.completed;

bool _transferring(MessageRow msg) =>
    msg.transferState == TransferState.inProgress;

/// The line under a bubble: delivery ticks for our messages, or a failure
/// with an optional [onRetry].
///
/// Ticks: ✓ sent, ✓✓ delivered, blue ✓✓ read. Peers on protocol v1 send no
/// receipts, so their messages stay at ✓.
Widget buildStatusLabel(MessageRow msg, {VoidCallback? onRetry}) {
  const padding = EdgeInsets.only(top: 2, left: 8, right: 8);
  const labelStyle = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.bold,
    letterSpacing: 0.2,
  );
  if (msg.transferState == TransferState.failed ||
      msg.delivery == DeliveryStatus.failed) {
    final label = Text(
      onRetry == null ? 'Failed' : 'Failed · Tap to retry',
      style: labelStyle.copyWith(color: Colors.red[700]),
    );
    return Padding(
      padding: padding,
      child: onRetry == null ? label : InkWell(onTap: onRetry, child: label),
    );
  }
  if (msg.transferState == TransferState.canceled) {
    return Padding(
      padding: padding,
      child: Text(
        'Cancelled',
        style: labelStyle.copyWith(color: Colors.grey[600]),
      ),
    );
  }
  if (msg.transferState == TransferState.paused) {
    final progress = msg.transferProgress;
    final percent = progress == null || progress <= 0
        ? ''
        : ' at ${(progress * 100).floor()}%';
    return Padding(
      padding: padding,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.pause_circle_outline, size: 13, color: Colors.grey[600]),
          const SizedBox(width: 3),
          Text(
            'Paused$percent · resumes when connected',
            style: labelStyle.copyWith(
              color: Colors.grey[600],
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
  if (!msg.outgoing) return const SizedBox.shrink();

  final Widget indicator = switch (msg.delivery) {
    DeliveryStatus.queued => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.schedule, size: 13, color: Colors.grey[600]),
        const SizedBox(width: 3),
        Text(
          'Waiting for connection',
          style: labelStyle.copyWith(
            color: Colors.grey[600],
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    ),
    DeliveryStatus.sending => Icon(
      Icons.schedule,
      size: 14,
      color: Colors.grey[500],
    ),
    DeliveryStatus.sent => Icon(Icons.done, size: 15, color: Colors.grey[600]),
    DeliveryStatus.delivered => Icon(
      Icons.done_all,
      size: 15,
      color: Colors.grey[600],
    ),
    DeliveryStatus.read => const Icon(
      Icons.done_all,
      size: 15,
      color: Colors.lightBlue,
    ),
    _ => const SizedBox.shrink(),
  };
  return Padding(
    padding: padding,
    child: Semantics(label: _deliveryLabel(msg.delivery), child: indicator),
  );
}

String _deliveryLabel(DeliveryStatus status) => switch (status) {
  DeliveryStatus.queued => 'Waiting for connection',
  DeliveryStatus.sending => 'Sending',
  DeliveryStatus.sent => 'Sent',
  DeliveryStatus.delivered => 'Delivered',
  DeliveryStatus.read => 'Read',
  DeliveryStatus.failed => 'Failed',
  DeliveryStatus.received => 'Received',
};

/// A notice from the app inside a conversation (for example a changed
/// security key), centred and unlike a message bubble.
Widget buildSystemNotice(MessageRow msg, BuildContext context) {
  final colorScheme = Theme.of(context).colorScheme;
  return Center(
    child: Container(
      margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 24),
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.shield_outlined, size: 18, color: colorScheme.error),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              msg.body,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colorScheme.onErrorContainer,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

Widget getWidgetForMsg(MessageRow msg, BuildContext context) {
  if (msg.kind == MessageKind.image) {
    return Stack(
      alignment: Alignment.center,
      children: [
        Container(
          // margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: msg.outgoing
                ? ChatColors.of(context).outgoingBubble
                : ChatColors.of(context).incomingBubble,
            borderRadius: BorderRadius.circular(16),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: !isAttachmentReady(msg)
                ? SizedBox(height: 180, width: 180)
                : Image.file(
                    File(msg.filePath!),
                    width: 180,
                    height: 180,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) => Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: SizedBox(
                        width: 180,
                        height: 180,
                        child: Center(
                          child: Text(
                            'Image not found',
                            style: TextStyle(
                              color: msg.outgoing
                                  ? ChatColors.of(context).onOutgoingBubble
                                  : ChatColors.of(context).onIncomingBubble,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ),
        if (msg.transferProgress != null && _transferring(msg))
          Positioned.fill(
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black26,
                borderRadius: BorderRadius.circular(16),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Center(
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: CircularProgressIndicator(
                      value: msg.transferProgress,
                      backgroundColor: Colors.white24,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        Colors.blueAccent,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  } else if (msg.kind == MessageKind.audio) {
    return KeepAliveMessageItem(
      child: Stack(
        children: [
          SizedBox(
            width: MediaQuery.of(context).size.width * (isMobile() ? 0.7 : 0.3),
            child: Padding(
              padding: const EdgeInsets.all(0.0),
              child: msg.filePath != null && isAttachmentReady(msg)
                  ? AudioPlayerWidget(
                      filePath: msg.filePath!,
                      isMe: msg.outgoing,
                    )
                  : Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(
                        vertical: 4,
                        horizontal: 4,
                      ),
                      decoration: BoxDecoration(
                        color: msg.outgoing
                            ? ChatColors.of(context).outgoingBubble
                            : ChatColors.of(context).incomingBubble,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.audiotrack,
                            color: msg.outgoing
                                ? ChatColors.of(
                                    context,
                                  ).onOutgoingBubble.withValues(alpha: 0.75)
                                : ChatColors.of(
                                    context,
                                  ).onIncomingBubble.withValues(alpha: 0.7),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              msg.fileName ?? 'Audio',
                              style: TextStyle(
                                color: msg.outgoing
                                    ? ChatColors.of(context).onOutgoingBubble
                                    : ChatColors.of(context).onIncomingBubble,
                              ),
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
          if (msg.transferProgress != null &&
              msg.transferProgress! < 1.0 &&
              _transferring(msg))
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.only(top: 0.0),
                child: Center(
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      value: msg.transferProgress,
                      backgroundColor: Colors.white24,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        Colors.blueAccent,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  } else if (msg.kind == MessageKind.video) {
    return KeepAliveMessageItem(
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 180,
            height: 180,
            // margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: msg.outgoing
                  ? ChatColors.of(context).outgoingBubble
                  : ChatColors.of(context).incomingBubble,
              borderRadius: BorderRadius.circular(16),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: !isAttachmentReady(msg)
                  ? SizedBox(height: 180, width: 180)
                  : Stack(
                      alignment: Alignment.center,
                      children: [
                        // Video thumbnail
                        VideoThumbnailWidget(filePath: msg.filePath!),
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.black45,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.play_arrow,
                            color: Colors.white,
                            size: 48,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
          if (msg.transferProgress != null && _transferring(msg))
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.black26,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Center(
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: CircularProgressIndicator(
                      value: msg.transferProgress,
                      backgroundColor: Colors.white24,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        Colors.blueAccent,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  } else if (msg.kind == MessageKind.file) {
    return Stack(
      alignment: Alignment.center,
      children: [
        Container(
          // padding: const EdgeInsets.all(2),
          // margin: const EdgeInsets.symmetric(vertical: 4),
          decoration: BoxDecoration(
            color: msg.outgoing
                ? ChatColors.of(context).outgoingBubble
                : ChatColors.of(context).incomingBubble,
            borderRadius: BorderRadius.circular(16),
          ),
          child: SizedBox(
            width: MediaQuery.of(context).size.width * (isMobile() ? 0.7 : 0.3),
            child: ListTile(
              leading: getFileIcon(msg.fileName),
              title: Text(
                msg.fileName ?? 'File',
                style: TextStyle(
                  color: msg.outgoing
                      ? ChatColors.of(context).onOutgoingBubble
                      : ChatColors.of(context).onIncomingBubble,
                ),
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
              ),
              subtitle: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    getFileType(msg.fileName),
                    style: TextStyle(
                      fontSize: 10,
                      color: msg.outgoing
                          ? ChatColors.of(
                              context,
                            ).onOutgoingBubble.withValues(alpha: 0.75)
                          : ChatColors.of(
                              context,
                            ).onIncomingBubble.withValues(alpha: 0.7),
                    ),
                  ),
                  msg.filePath != null
                      ? Text(
                          ' \u2022 ${formatFileSize(msg.filePath)}',
                          style: TextStyle(
                            fontSize: 10,
                            color: msg.outgoing
                                ? ChatColors.of(
                                    context,
                                  ).onOutgoingBubble.withValues(alpha: 0.75)
                                : ChatColors.of(
                                    context,
                                  ).onIncomingBubble.withValues(alpha: 0.7),
                          ),
                        )
                      : const SizedBox.shrink(),
                ],
              ),
            ),
          ),
        ),
        if (msg.transferProgress != null && _transferring(msg))
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                color: Colors.black26,
              ),
              child: Center(
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: CircularProgressIndicator(
                    value: msg.transferProgress,
                    backgroundColor: Colors.white30,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      Colors.blueAccent,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  } else if (msg.kind == MessageKind.call) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      // width: MediaQuery.of(context).size.width * 0.5,
      margin: EdgeInsets.symmetric(vertical: 4, horizontal: 4),
      // clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        // color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.5),
      ),
      constraints: BoxConstraints(
        maxWidth: MediaQuery.of(context).size.width * (isMobile() ? 0.5 : 0.3),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            msg.outgoing ? Icons.call_made : Icons.call_received,
            color: msg.outgoing ? Colors.indigo : Colors.green,
            size: 20,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Builder(
              builder: (_) {
                // Outgoing
                if (msg.outgoing) {
                  if (msg.body == 'Outgoing') {
                    if (msg.callDuration == null || msg.callDuration!.isEmpty) {
                      // Not answered
                      return Text(
                        'Not answered',
                        style: TextStyle(
                          color: Colors.red,
                          fontWeight: FontWeight.w500,
                        ),
                      );
                    } else {
                      return Text(
                        'Outgoing • ${msg.callDuration}',
                        style: TextStyle(
                          // color: Theme.of(context).primaryColor,
                          fontWeight: FontWeight.w500,
                        ),
                      );
                    }
                  }
                } else {
                  // Incoming
                  // if (msg.body == 'Outgoing') {
                  // This is an incoming missed call
                  if (msg.callDuration == null || msg.callDuration!.isEmpty) {
                    return Text(
                      'Missed Voice call',
                      style: TextStyle(
                        color: Colors.red,
                        fontWeight: FontWeight.w500,
                      ),
                    );
                  } else {
                    return Text(
                      'Incoming • ${msg.callDuration}',
                      style: TextStyle(
                        color: Colors.green,
                        fontWeight: FontWeight.w500,
                      ),
                    );
                  }
                  // }
                }
                // Fallback
                return Text(
                  msg.body,
                  style: TextStyle(
                    color: Colors.black87,
                    fontWeight: FontWeight.w500,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  } else {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10.0, horizontal: 16.0),
      child: Text(
        msg.body,
        style: TextStyle(
          color: msg.outgoing
              ? Colors.white
              : Theme.of(context).colorScheme.onSecondary,
        ),
      ),
    );
  }
}

String formatTime(DateTime dt) {
  final now = DateTime.now();
  if (now.difference(dt).inDays == 0) {
    return "${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}";
  } else if (now.difference(dt).inDays == 1) {
    return 'Yesterday';
  } else {
    return "${dt.day}/${dt.month}/${dt.year}";
  }
}

bool isMobile() {
  return defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;
}

class KeepAliveMessageItem extends StatefulWidget {
  final Widget child;
  const KeepAliveMessageItem({required this.child, super.key});

  @override
  KeepAliveMessageItemState createState() => KeepAliveMessageItemState();
}

class KeepAliveMessageItemState extends State<KeepAliveMessageItem>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class AttachmentAction extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;

  const AttachmentAction({
    super.key,
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            backgroundColor: color.withValues(alpha: 0.15),
            radius: 24,
            child: Icon(icon, color: color, size: 28),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}
