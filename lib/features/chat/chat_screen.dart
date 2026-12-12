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

/// Full-screen conversation, used on phones.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.peerId});

  final String peerId;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  static const int _pageSize = 100;

  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  /// Selected messages by id.
  final Map<String, MessageRow> _selectedMessages = {};
  bool get _isSelectionMode => _selectedMessages.isNotEmpty;

  /// How many of the newest messages are loaded; grows as the user scrolls
  /// back.
  int _limit = _pageSize;

  String get _peerId => widget.peerId;

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(chatServiceProvider).markRead(_peerId));
    _scrollController.addListener(_onScroll);
  }

  /// The list is reversed (newest at the bottom, offset 0), so reaching the
  /// max extent means the oldest loaded message is visible.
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
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void showSnackbar(String message) {
    SnackbarUtil.show(context, message: message);
  }

  Future<void> _sendMessage() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    _controller.clear();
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

  Future<void> _deleteSelected({required bool deleteMedia}) async {
    final ids = _selectedMessages.keys.toList();
    setState(_selectedMessages.clear);
    await ref
        .read(chatServiceProvider)
        .deleteMessages(_peerId, ids, deleteMedia: deleteMedia);
  }

  @override
  Widget build(BuildContext context) {
    final connProvider = ref.watch(connectionStateProvider);
    final callProvider = ref.read(callStateProvider);
    final peer = ref.watch(peerProvider(_peerId)).value;
    final name =
        peer?.displayName ?? connProvider.discovered[_peerId] ?? 'Unknown';
    final messages =
        ref
            .watch(conversationProvider((peerId: _peerId, limit: _limit)))
            .value ??
        const <MessageRow>[];
    return Builder(
      builder: (context) {
        // Determine status
        String statusText;
        Color statusColor;
        final isConnected = connProvider.connectedPeers.any(
          (p) => p.userId == _peerId,
        );
        if (isConnected) {
          statusText = 'Connected';
          statusColor = Colors.green;
        } else {
          statusText = 'Not Available';
          statusColor = Colors.grey;
        }
        final colorScheme = Theme.of(context).colorScheme;
        // Main UI
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (bool didPop, _) async {
            if (didPop) {
              return;
            }
            if (_isSelectionMode) {
              setState(() {
                _selectedMessages.clear();
              });
              return;
            }
            if (context.mounted) {
              Navigator.of(context).pop();
            }
          },
          child: Scaffold(
            appBar: _isSelectionMode
                ? AppBar(
                    leading: IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () =>
                          setState(() => _selectedMessages.clear()),
                    ),
                    title: Text('${_selectedMessages.length}'),
                    actions: [
                      if (_selectedMessages.length == 1 &&
                          _selectedMessages.values.first.kind ==
                              MessageKind.text)
                        IconButton(
                          icon: const Icon(Icons.copy),
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(
                                text: _selectedMessages.values.first.body,
                              ),
                            );
                            showSnackbar('Message copied');
                          },
                        ),
                      IconButton(
                        icon: const Icon(Icons.delete),
                        onPressed: () {
                          final messagesToDelete = _selectedMessages.values
                              .toList();

                          // Check if any selected message contains media (file, image, audio, video)
                          final bool containsMedia = messagesToDelete.any(
                            (msg) => msg.filePath != null,
                          );

                          // Show dialog
                          if (messagesToDelete.isEmpty) return;
                          if (!containsMedia) {
                            // Only text messages, simple confirm dialog
                            showDialog<void>(
                              context: context,
                              builder: (context) => AlertDialog(
                                title: Text(
                                  'Delete${_selectedMessages.length > 1 ? ' ${_selectedMessages.length}' : ''} message${_selectedMessages.length > 1 ? 's' : ''}?',
                                  style: TextStyle(fontSize: 18),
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
                                      await _deleteSelected(deleteMedia: false);
                                    },
                                    child: const Text(
                                      'Delete',
                                      style: TextStyle(color: Colors.red),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          } else {
                            // Contains media, ask if want to delete from storage too
                            bool deleteMediaFromStorage = false;
                            showDialog<void>(
                              context: context,
                              builder: (context) {
                                return StatefulBuilder(
                                  builder: (context, setState) => AlertDialog(
                                    title: Text(
                                      'Delete${_selectedMessages.length > 1 ? ' ${_selectedMessages.length}' : ''} message${_selectedMessages.length > 1 ? 's' : ''}?',
                                      style: TextStyle(fontSize: 18),
                                    ),
                                    content: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        CheckboxListTile(
                                          value: deleteMediaFromStorage,
                                          onChanged: (val) {
                                            setState(() {
                                              deleteMediaFromStorage =
                                                  val ?? false;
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
                                          await _deleteSelected(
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
                      ),
                      IconButton(
                        icon: const Icon(Icons.forward),
                        onPressed: () {
                          // Forward logic for selected messages
                          showSnackbar('Not implemented');
                        },
                      ),
                    ],
                  )
                : AppBar(
                    elevation: 10,
                    title: Builder(
                      builder: (context) {
                        return Column(
                          mainAxisAlignment: MainAxisAlignment.start,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(name),
                            Text(
                              statusText,
                              style: TextStyle(
                                color: statusColor,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    actions: [
                      Builder(
                        builder: (context) {
                          final isConnected = connProvider.connectedPeers.any(
                            (p) => p.userId == _peerId,
                          );
                          return IconButton(
                            icon: const Icon(Icons.call),
                            onPressed: isConnected
                                ? () async {
                                    try {
                                      final id = DateTime.now()
                                          .toIso8601String();
                                      final callPeer = CallPeer(
                                        id: _peerId,
                                        name: name,
                                      );
                                      callProvider.startOutgoingCall(
                                        _peerId,
                                        id,
                                      );
                                      await ConnectionService.sendCallInvite(
                                        _peerId,
                                        id,
                                      );
                                      if (Platform.isAndroid ||
                                          Platform.isIOS) {
                                        if (context.mounted) {
                                          Navigator.of(context).push(
                                            MaterialPageRoute<void>(
                                              builder: (_) =>
                                                  CallScreen(user: callPeer),
                                            ),
                                          );
                                        }
                                      } else {
                                        DraggableOverlayService().showOverlay(
                                          callPeer,
                                        );
                                      }
                                    } on Exception catch (e) {
                                      showSnackbar(e.toString());
                                    }
                                  }
                                : () {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'User not available for call',
                                        ),
                                      ),
                                    );
                                  },
                            tooltip: 'Voice Call',
                          );
                        },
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
                                              deleteMediaFromStorage =
                                                  val ?? false;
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
                                                deleteMedia:
                                                    deleteMediaFromStorage,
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
            body: Column(
              children: [
                Expanded(
                  child: Builder(
                    builder: (context) {
                      // Oldest first, for the media viewers.
                      final chronological = messages.reversed.toList();
                      return ListView.builder(
                        controller: _scrollController,
                        reverse: true,
                        scrollCacheExtent: const ScrollCacheExtent.pixels(500),
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        itemCount: messages.length,
                        itemBuilder: (context, index) {
                          final msg = messages[index];
                          return LongPressWrapper(
                            key: ValueKey(msg.id),
                            onLongPress: () {
                              setState(() {
                                _selectedMessages[msg.id] = msg;
                              });
                            },
                            onTap: () async {
                              if (_isSelectionMode) {
                                setState(() {
                                  if (_selectedMessages.containsKey(msg.id)) {
                                    _selectedMessages.remove(msg.id);
                                  } else {
                                    _selectedMessages[msg.id] = msg;
                                  }
                                });
                              } else if (msg.kind == MessageKind.image) {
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
                                final int cIndex = filePaths.indexOf(
                                  msg.filePath!,
                                );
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
                                final int vIndex = videoPaths.indexOf(
                                  msg.filePath!,
                                );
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
                                final result = await OpenFile.open(
                                  msg.filePath!,
                                );
                                if (result.type != ResultType.done) {
                                  if (context.mounted) {
                                    showSnackbar('Error: ${result.message}');
                                  }
                                }
                              }
                            },
                            child: Container(
                              color: _selectedMessages.containsKey(msg.id)
                                  ? Colors.blue.withValues(alpha: .2)
                                  : Colors.transparent,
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
                                            MediaQuery.of(context).size.width *
                                            0.8,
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
                        },
                      );
                    },
                  ),
                ),
                Container(
                  decoration: BoxDecoration(
                    color: colorScheme.surface,
                    border: Border(
                      top: BorderSide(
                        color: colorScheme.outline.withValues(alpha: 0.08),
                      ),
                    ),
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(16),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: .10),
                        blurRadius: 8,
                        offset: const Offset(0, -2),
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8.0),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              color: colorScheme.surface,
                              borderRadius: const BorderRadius.all(
                                Radius.circular(18),
                              ),
                            ),
                            child: Row(
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.attach_file),
                                  onPressed: isConnected
                                      ? () async {
                                          showModalBottomSheet<void>(
                                            context: context,
                                            backgroundColor: Colors.transparent,
                                            isScrollControlled: true,
                                            shape: const RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.vertical(
                                                    top: Radius.circular(28),
                                                  ),
                                            ),
                                            builder: (context) => SafeArea(
                                              child: Container(
                                                decoration: BoxDecoration(
                                                  color: Theme.of(
                                                    context,
                                                  ).colorScheme.surface,
                                                  borderRadius:
                                                      const BorderRadius.vertical(
                                                        top: Radius.circular(
                                                          28,
                                                        ),
                                                      ),
                                                  boxShadow: [
                                                    BoxShadow(
                                                      color: Colors.black
                                                          .withValues(
                                                            alpha: 0.08,
                                                          ),
                                                      blurRadius: 16,
                                                      offset: const Offset(
                                                        0,
                                                        -4,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      vertical: 24,
                                                      horizontal: 8,
                                                    ),
                                                child: Column(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Container(
                                                      width: 40,
                                                      height: 4,
                                                      margin:
                                                          const EdgeInsets.only(
                                                            bottom: 16,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        color: Colors.grey[300],
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              2,
                                                            ),
                                                      ),
                                                    ),
                                                    Row(
                                                      mainAxisAlignment:
                                                          MainAxisAlignment
                                                              .spaceEvenly,
                                                      children: [
                                                        AttachmentAction(
                                                          icon: Icons.image,
                                                          color: Colors.purple,
                                                          label: 'Image',
                                                          onTap: () {
                                                            Navigator.pop(
                                                              context,
                                                            );
                                                            pickImage(
                                                              ref.read(
                                                                chatServiceProvider,
                                                              ),
                                                              _peerId,
                                                              showSnackbar,
                                                            );
                                                          },
                                                        ),
                                                        AttachmentAction(
                                                          icon: Icons
                                                              .video_collection,
                                                          color:
                                                              Colors.redAccent,
                                                          label: 'Video',
                                                          onTap: () {
                                                            Navigator.pop(
                                                              context,
                                                            );
                                                            pickVideo(
                                                              ref.read(
                                                                chatServiceProvider,
                                                              ),
                                                              _peerId,
                                                              showSnackbar,
                                                            );
                                                          },
                                                        ),
                                                        AttachmentAction(
                                                          icon:
                                                              Icons.audio_file,
                                                          color: Colors.teal,
                                                          label: 'Audio',
                                                          onTap: () {
                                                            Navigator.pop(
                                                              context,
                                                            );
                                                            pickFile(
                                                              MessageKind.audio,
                                                              ref.read(
                                                                chatServiceProvider,
                                                              ),
                                                              _peerId,
                                                              showSnackbar,
                                                            );
                                                          },
                                                        ),
                                                        AttachmentAction(
                                                          icon: Icons
                                                              .insert_drive_file,
                                                          color:
                                                              Colors.blueGrey,
                                                          label: 'File',
                                                          onTap: () {
                                                            Navigator.pop(
                                                              context,
                                                            );
                                                            pickFile(
                                                              MessageKind.file,
                                                              ref.read(
                                                                chatServiceProvider,
                                                              ),
                                                              _peerId,
                                                              showSnackbar,
                                                            );
                                                          },
                                                        ),
                                                      ],
                                                    ),
                                                    const SizedBox(height: 16),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          );
                                        }
                                      : null,
                                ),
                                Expanded(
                                  child: TextField(
                                    controller: _controller,
                                    minLines: 1,
                                    maxLines: 6,
                                    decoration: const InputDecoration(
                                      hintText: 'Type a message...',
                                      fillColor: Colors.transparent,
                                    ),
                                    onSubmitted: (_) => _sendMessage(),
                                    onChanged: (value) {
                                      setState(
                                        () {},
                                      ); // Rebuild to show/hide audio recorder
                                    },
                                    enabled: isConnected,
                                  ),
                                ),
                                IconButton(
                                  onPressed: () => isConnected
                                      ? openCamera(
                                          ref.read(chatServiceProvider),
                                          _peerId,
                                          showSnackbar,
                                        )
                                      : null,
                                  icon: const Icon(Icons.camera_alt),
                                ),
                              ],
                            ),
                          ),
                        ),
                        _controller.text.trim().isEmpty
                            ? AudioRecorderWidget(
                                onRecordingComplete: onAudioRecordingComplete,
                                isConnected: isConnected,
                              )
                            : ElevatedButton(
                                onPressed: isConnected ? _sendMessage : null,
                                style: ElevatedButton.styleFrom(
                                  shape: const CircleBorder(),
                                  padding: const EdgeInsets.all(12),
                                ),
                                child: const Icon(
                                  Icons.send,
                                  color: Colors.white,
                                  size: 28,
                                ),
                              ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class LongPressWrapper extends StatelessWidget {
  final Widget child;
  final VoidCallback? onLongPress;
  final VoidCallback? onTap;

  const LongPressWrapper({
    super.key,
    required this.child,
    this.onLongPress,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onLongPress: onLongPress,
      onTap: onTap,
      child: child,
    );
  }
}
