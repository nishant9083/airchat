import 'dart:async';
import 'dart:io';

import 'package:airchat/app/providers/connection_state_provider.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/features/calls/call_overlay_service.dart';
import 'package:airchat/features/calls/call_peer.dart';
import 'package:airchat/features/calls/call_state_provider.dart';
import 'package:airchat/features/calls/calling_screen.dart';
import 'package:airchat/features/chat/media_selection.dart';
import 'package:airchat/features/chat/widgets/audio_recorder.dart';
import 'package:airchat/features/chat/widgets/chat_screen_helpers.dart';
import 'package:airchat/shared/media/image_viewer.dart';
import 'package:airchat/shared/media/video_viewer.dart';
import 'package:airchat/shared/widgets/snackbar_util.dart';
import 'package:airchat/transport/connection_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_file/open_file.dart';

/// Conversation pane of the desktop layout.
class DesktopChatSection extends ConsumerStatefulWidget {
  final String peerId;
  final VoidCallback? onBack;
  final VoidCallback? onInfoToggle;

  const DesktopChatSection({
    super.key,
    required this.peerId,
    this.onBack,
    this.onInfoToggle,
  });

  @override
  ConsumerState<DesktopChatSection> createState() => _DesktopChatSectionState();
}

class _DesktopChatSectionState extends ConsumerState<DesktopChatSection> {
  static const int _pageSize = 100;

  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  late final FocusNode _messageFocusNode;
  String? _hoveredMessageId;

  /// How many of the newest messages are loaded; grows as the user scrolls
  /// back.
  int _limit = _pageSize;

  String get _peerId => widget.peerId;

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(chatServiceProvider).markRead(_peerId));

    _messageFocusNode = FocusNode(
      onKeyEvent: (FocusNode node, KeyEvent evt) {
        if (!HardwareKeyboard.instance.isShiftPressed &&
            evt.logicalKey.keyLabel == 'Enter') {
          if (evt is KeyDownEvent) {
            unawaited(_sendMessage());
          }
          return KeyEventResult.handled;
        } else {
          return KeyEventResult.ignored;
        }
      },
    );

    _scrollController.addListener(_onScroll);
  }

  /// The list is reversed (newest at offset 0), so the max extent is the
  /// oldest loaded message.
  void _onScroll() {
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 200) {
      final loaded =
          ref
              .read(conversationProvider((peerId: _peerId, limit: _limit)))
              .value
              ?.length ??
          0;
      if (loaded >= _limit) setState(() => _limit += _pageSize);
    }
  }

  void _scrollToBottom() {
    if (_scrollController.hasClients) {
      unawaited(
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        ),
      );
    }
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    _messageFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final connProvider = ref.watch(connectionStateProvider);
    final callProvider = ref.read(callStateProvider);
    final peer = ref.watch(peerProvider(_peerId)).value;
    final user = CallPeer(
      id: _peerId,
      name: peer?.displayName ?? connProvider.discovered[_peerId] ?? 'Unknown',
    );
    final messages =
        ref
            .watch(conversationProvider((peerId: _peerId, limit: _limit)))
            .value ??
        const <MessageRow>[];
    final chronological = messages.reversed.toList();
    return Builder(
      builder: (context) {
        // Determine status
        String statusText;
        Color statusColor;
        final isConnected = connProvider.connectedPeers.any(
          (p) => p.userId == user.id,
        );
        final isAvailable = connProvider.discovered.containsKey(user.id);
        if (isConnected) {
          statusText = 'Connected';
          statusColor = Colors.green;
        } else if (isAvailable) {
          statusText = 'Available';
          statusColor = Colors.blueAccent;
        } else {
          statusText = 'Not Available';
          statusColor = Colors.blueGrey;
        }

        return Column(
          children: [
            // Chat header
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
              decoration: BoxDecoration(
                color: colorScheme.surface,
                border: Border(
                  bottom: BorderSide(
                    color: colorScheme.outline.withValues(alpha: .12),
                  ),
                ),
              ),
              child: Row(
                children: [
                  if (widget.onBack != null)
                    IconButton(
                      icon: const Icon(Icons.arrow_back_ios),
                      onPressed: widget.onBack,
                      // tooltip: 'Back',
                      color: colorScheme.onSurface,
                      hoverColor: Colors.transparent,
                    ),
                  SizedBox(width: 8),
                  CircleAvatar(
                    backgroundColor: statusColor,
                    radius: 22,
                    child: Text(
                      user.name.isNotEmpty ? user.name[0] : '?',
                      style: const TextStyle(color: Colors.white, fontSize: 22),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user.name,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      Text(statusText, style: TextStyle(color: statusColor)),
                    ],
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.call),
                    onPressed: (isConnected || isAvailable)
                        ? () async {
                            try {
                              final id = DateTime.now().toIso8601String();
                              callProvider.startOutgoingCall(user.id, id);
                              await ConnectionService.sendCallInvite(
                                user.id,
                                id,
                              );
                              if (Platform.isAndroid || Platform.isIOS) {
                                if (context.mounted) {
                                  Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => CallScreen(user: user),
                                    ),
                                  );
                                }
                              } else {
                                DraggableOverlayService().showOverlay(user);
                              }
                            } catch (e) {
                              showSnackbar(e.toString());
                            }
                          }
                        : () {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('User not available for call'),
                              ),
                            );
                          },
                    tooltip: 'Voice Call',
                  ),
                  // IconButton(
                  //   icon: const Icon(Icons.videocam, ),
                  //   onPressed: null, // Video call not implemented yet
                  //   tooltip: 'Video Call',
                  // ),
                  if (widget.onInfoToggle != null)
                    IconButton(
                      icon: const Icon(Icons.info_outline),
                      onPressed: widget.onInfoToggle,
                      tooltip: 'User Info',
                    ),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert),
                    tooltip: 'More options',
                    onSelected: (value) {
                      if (value == 'mute') {
                        showSnackbar('Mute notifications not implemented');
                      } else if (value == 'clear') {
                        bool deleteMediaFromStorage = false;

                        showDialog<void>(
                          context: context,
                          builder: (context) {
                            return StatefulBuilder(
                              builder: (context, setState) => AlertDialog(
                                title: Text(
                                  'Clear this chat?',
                                  style: TextStyle(fontSize: 18),
                                ),
                                content: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CheckboxListTile(
                                      value: deleteMediaFromStorage,
                                      onChanged: (val) {
                                        setState(() {
                                          deleteMediaFromStorage = val ?? false;
                                        });
                                      },
                                      title: const Text(
                                        'Delete media from device',
                                      ),
                                      controlAffinity:
                                          ListTileControlAffinity.leading,
                                      side: BorderSide(
                                        color: colorScheme.onTertiary,
                                      ),
                                    ),
                                  ],
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.of(context).pop(),
                                    child: Text(
                                      'Cancel',
                                      style: TextStyle(
                                        color: colorScheme.onTertiary,
                                      ),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () async {
                                      Navigator.of(context).pop();
                                      await ref
                                          .read(chatServiceProvider)
                                          .clearConversation(
                                            _peerId,
                                            deleteMedia: deleteMediaFromStorage,
                                          );
                                    },
                                    child: const Text(
                                      'Delete',
                                      style: TextStyle(color: Colors.red),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        );
                      }
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                        value: 'mute',
                        child: Text('Mute notifications'),
                      ),
                      const PopupMenuItem(
                        value: 'clear',
                        child: Text('Clear Chat'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            // Messages area
            Expanded(
              child: ListView.builder(
                controller: _scrollController,
                reverse: true,
                scrollCacheExtent: const ScrollCacheExtent.pixels(500),
                padding: const EdgeInsets.symmetric(vertical: 4),
                itemCount: messages.length,
                itemBuilder: (context, idx) {
                  final msg = messages[idx];

                  final Widget bubble = GestureDetector(
                    onTap: () async {
                      if (msg.kind == MessageKind.image) {
                        if (!isAttachmentReady(msg)) {
                          return;
                        }
                        final List<String> filePaths = chronological
                            .where(
                              (m) =>
                                  m.kind == MessageKind.image &&
                                  m.filePath != null,
                            )
                            .map((m) => m.filePath!)
                            .toList();
                        final int cIndex = filePaths.indexOf(msg.filePath!);
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => FullScreenImageViewer(
                              filePaths: filePaths,
                              initialIndex: cIndex,
                            ),
                            barrierDismissible: true,
                          ),
                        );
                      } else if (msg.kind == MessageKind.video) {
                        if (!isAttachmentReady(msg)) {
                          return;
                        }
                        final List<String> videoPaths = chronological
                            .where(
                              (m) =>
                                  m.kind == MessageKind.video &&
                                  m.filePath != null,
                            )
                            .map((m) => m.filePath!)
                            .toList();
                        final int vIndex = videoPaths.indexOf(msg.filePath!);
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => VideoViewer(
                              filePaths: videoPaths,
                              initialIndex: vIndex,
                              // tag: msg.filePath,
                            ),
                            barrierDismissible: true,
                          ),
                        );
                      } else if (msg.kind == MessageKind.file) {
                        if (!isAttachmentReady(msg)) {
                          return;
                        }
                        final result = await OpenFile.open(msg.filePath!);
                        if (result.type != ResultType.done) {
                          if (context.mounted) {
                            showSnackbar('Error: ${result.message}');
                          }
                        }
                      }
                    },
                    child: Container(
                      // color: _selectedMessages.containsKey(index)
                      //     ? Colors.blue.withValues(alpha: .2)
                      //     : null,
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        crossAxisAlignment: msg.outgoing
                            ? CrossAxisAlignment.end
                            : CrossAxisAlignment.start,
                        children: [
                          Align(
                            alignment: msg.outgoing
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            child: Container(
                              constraints: BoxConstraints(
                                maxWidth:
                                    MediaQuery.of(context).size.width * 0.4,
                              ),
                              decoration: BoxDecoration(
                                color: msg.outgoing
                                    ? Theme.of(context).primaryColor
                                    : colorScheme.secondary,
                                borderRadius: BorderRadius.circular(16),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black12,
                                    blurRadius: 4,
                                    offset: Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: getWidgetForMsg(msg, context),
                            ),
                          ),
                          buildStatusLabel(msg),
                        ],
                      ),
                    ),
                  );
                  return MessageBubbleWithMenu(
                    key: ValueKey(msg.id),
                    isText: msg.kind == MessageKind.text,
                    isMe: msg.outgoing,
                    hovered: _hoveredMessageId == msg.id,
                    onHover: () => setState(() => _hoveredMessageId = msg.id),
                    onExit: () => setState(() => _hoveredMessageId = null),
                    onMenuSelected: (action) async {
                      if (action == 'copy') {
                        if (msg.kind == MessageKind.text) {
                          await Clipboard.setData(
                            ClipboardData(text: msg.body),
                          );
                          showSnackbar('Message copied');
                        }
                        // Optionally handle copy for other types
                      } else if (action == 'forward') {
                        showSnackbar('Forward not implemented');
                      } else if (action == 'delete') {
                        await ref.read(chatServiceProvider).deleteMessages(
                          _peerId,
                          [msg.id],
                        );
                      }
                    },
                    child: bubble,
                  );
                },
              ),
            ),
            // Message input
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
              decoration: BoxDecoration(
                color: colorScheme.surface,
                border: Border(
                  top: BorderSide(
                    color: colorScheme.outline.withValues(alpha: 0.08),
                  ),
                ),
                boxShadow: [
                  if (Theme.of(context).brightness == Brightness.light)
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 12,
                      offset: const Offset(0, -2),
                    ),
                ],
              ),
              child: Row(
                children: [
                  IconButton(
                    icon: Icon(
                      Icons.attach_file,
                      color: isConnected
                          ? null
                          : colorScheme.onSurface.withValues(alpha: 0.4),
                    ),
                    onPressed: () {
                      if (isConnected) {
                        // Show the menu at the click position by using RenderBox and localToGlobal
                        final RenderBox button =
                            context.findRenderObject() as RenderBox;
                        final Offset buttonPosition = button.localToGlobal(
                          Offset.zero,
                        );
                        final Size buttonSize = button.size;
                        showMenu(
                          context: context,
                          color: colorScheme.primary,
                          position: RelativeRect.fromLTRB(
                            buttonPosition.dx,
                            buttonPosition.dy + buttonSize.height,
                            buttonPosition.dx + buttonSize.width,
                            buttonPosition.dy,
                          ),
                          items: [
                            PopupMenuItem<void>(
                              child: ListTile(
                                leading: Icon(Icons.image, color: Colors.white),
                                title: Text(
                                  'Send Image',
                                  style: TextStyle(color: Colors.white),
                                ),
                                onTap: () {
                                  Navigator.pop(context);
                                  pickImage(
                                    ref.read(chatServiceProvider),
                                    _peerId,
                                    showSnackbar,
                                  );
                                },
                              ),
                            ),
                            PopupMenuItem<void>(
                              child: ListTile(
                                leading: Icon(
                                  Icons.video_collection,
                                  color: Colors.white,
                                ),
                                title: Text(
                                  'Send Video',
                                  style: TextStyle(color: Colors.white),
                                ),
                                onTap: () {
                                  Navigator.pop(context);
                                  pickVideo(
                                    ref.read(chatServiceProvider),
                                    _peerId,
                                    showSnackbar,
                                  );
                                },
                              ),
                            ),
                            PopupMenuItem<void>(
                              child: ListTile(
                                leading: Icon(
                                  Icons.audio_file,
                                  color: Colors.white,
                                ),
                                title: Text(
                                  'Send Audio',
                                  style: TextStyle(color: Colors.white),
                                ),
                                onTap: () {
                                  Navigator.pop(context);
                                  pickFile(
                                    MessageKind.audio,
                                    ref.read(chatServiceProvider),
                                    _peerId,
                                    showSnackbar,
                                  );
                                },
                              ),
                            ),
                            PopupMenuItem<void>(
                              child: ListTile(
                                leading: Icon(
                                  Icons.insert_drive_file,
                                  color: Colors.white,
                                ),
                                title: Text(
                                  'Send File',
                                  style: TextStyle(color: Colors.white),
                                ),
                                onTap: () {
                                  Navigator.pop(context);
                                  pickFile(
                                    MessageKind.file,
                                    ref.read(chatServiceProvider),
                                    _peerId,
                                    showSnackbar,
                                  );
                                },
                              ),
                            ),
                          ],
                        );
                      }
                    },
                    tooltip: 'Attach File',
                  ),
                  Expanded(
                    child: TextField(
                      controller: _messageController,
                      enabled: isConnected,
                      autofocus: true,
                      focusNode: _messageFocusNode,
                      minLines: 1,
                      maxLines: 6,
                      textCapitalization: TextCapitalization.sentences,
                      // keyboardType: TextInputType.multiline,
                      decoration: InputDecoration(
                        hintText: isConnected
                            ? 'Type a message...'
                            : 'Not connected',
                        hintStyle: TextStyle(
                          color: isConnected
                              ? colorScheme.onSurface.withValues(alpha: 0.6)
                              : colorScheme.onSurface.withValues(alpha: 0.4),
                          fontSize: 14,
                        ),
                        filled: true,
                        fillColor: colorScheme.surface,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                          borderSide: BorderSide.none,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                          borderSide: BorderSide(
                            color: colorScheme.primary.withValues(alpha: 0.3),
                            width: 1.5,
                          ),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 12,
                          horizontal: 20,
                        ),
                      ),
                      style: TextStyle(
                        fontSize: 14,
                        color: isConnected
                            ? colorScheme.onSurface
                            : colorScheme.onSurface.withValues(alpha: 0.4),
                      ),
                      // Remove onSubmitted to avoid double send
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 10),
                  IconButton(
                    onPressed: () => isConnected
                        ? openCamera(
                            ref.read(chatServiceProvider),
                            _peerId,
                            showSnackbar,
                          )
                        : null,
                    icon: Icon(
                      Icons.camera_alt,
                      color: isConnected
                          ? null
                          : colorScheme.onSurface.withValues(alpha: 0.4),
                    ),
                  ),
                  const SizedBox(width: 4),
                  _messageController.text.trim().isEmpty
                      ? AudioRecorderWidget(
                          onRecordingComplete: onAudioRecordingComplete,
                          isConnected: isConnected,
                        )
                      : FloatingActionButton(
                          heroTag: 'desktop',
                          mini: true,
                          backgroundColor: isConnected
                              ? colorScheme.primary
                              : colorScheme.onSurface.withValues(alpha: 0.2),
                          onPressed: () => isConnected ? _sendMessage() : null,
                          elevation: 0,
                          child: Icon(
                            Icons.send,
                            color: isConnected
                                ? Colors.white
                                : colorScheme.onSurface.withValues(alpha: 0.6),
                          ),
                        ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;
    _messageController.clear();
    setState(() {});
    _scrollToBottom();
    try {
      await ref.read(chatServiceProvider).sendText(_peerId, text);
    } catch (e) {
      showSnackbar('Failed to send message: $e');
    }
  }

  Future<void> onAudioRecordingComplete(
    String filePath,
    String fileName,
  ) async {
    _scrollToBottom();
    try {
      await ref
          .read(chatServiceProvider)
          .sendAttachment(
            _peerId,
            sourcePath: filePath,
            name: fileName,
            kind: MessageKind.audio,
            copy: false,
          );
    } catch (e) {
      showSnackbar('Failed to send audio recording: $e');
    }
  }

  void showSnackbar(String message) {
    SnackbarUtil.show(context, message: message);
  }
}

class MessageBubbleWithMenu extends StatelessWidget {
  final Widget child;
  final bool isText;
  final bool isMe;
  final bool hovered;
  final VoidCallback onHover;
  final VoidCallback onExit;
  final void Function(String action) onMenuSelected;

  const MessageBubbleWithMenu({
    required this.child,
    required this.isText,
    required this.isMe,
    required this.hovered,
    required this.onHover,
    required this.onExit,
    required this.onMenuSelected,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    bool isOpen = false;
    return MouseRegion(
      onHover: (_) => onHover(),
      onExit: (_) => !isOpen ? onExit() : null,
      // hitTestBehavior: HitTestBehavior.translucent,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          child,
          if (hovered)
            Positioned(
              top: 5,
              right: isMe ? 20 : null,
              left: isMe ? null : 20,
              child: PopupMenuButton<String>(
                // icon: Icon(Icons.keyboard_arrow_down_rounded, size: 20,),
                elevation: 20,
                onSelected: onMenuSelected,
                onOpened: () => isOpen = true,
                onCanceled: () => isOpen = false,
                itemBuilder: (context) => [
                  if (isText)
                    const PopupMenuItem(value: 'copy', child: Text('Copy')),
                  const PopupMenuItem(value: 'forward', child: Text('Forward')),
                  const PopupMenuItem(
                    value: 'delete',
                    child: Text('Delete', style: TextStyle(color: Colors.red)),
                  ),
                ],
                tooltip: 'Actions',
                color: Theme.of(context).cardColor,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(16),
                      topRight: Radius.circular(16),
                      //  bottomLeft: Radius.circular(0),
                      //  bottomRight: Radius.circular(16),
                    ),
                    color: isMe
                        ? Theme.of(context).colorScheme.primary
                        : Theme.of(context).colorScheme.secondary,
                  ),
                  child: Icon(Icons.keyboard_arrow_down_rounded, size: 24),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
