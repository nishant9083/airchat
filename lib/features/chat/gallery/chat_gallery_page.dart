import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/features/chat/open_attachment.dart';
import 'package:airchat/features/chat/widgets/media_tile.dart';
import 'package:airchat/features/chat/widgets/message_bubble.dart';
import 'package:airchat/shared/format/time_format.dart';
import 'package:airchat/shared/media/audio_player.dart';
import 'package:airchat/shared/media/voice_playback.dart';
import 'package:airchat/shared/widgets/empty_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Everything shared in one chat, in three tabs: photos and videos, files,
/// and voice notes; newest first and grouped by month. The app bar shows
/// how much space the chat's attachments take on this device.
class ChatGalleryPage extends ConsumerWidget {
  const ChatGalleryPage({super.key, required this.peerId});

  final String peerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Shares the chat's voice-note player; listening keeps it alive while
    // notes scroll out of view here too.
    ref.listen(voicePlaybackProvider(peerId), (_, _) {});
    final shared =
        ref.watch(sharedMediaProvider(peerId)).value ?? const <MessageRow>[];
    final name = ref.watch(peerProvider(peerId)).value?.displayName;
    final split = GalleryItems.of(shared);
    final total = shared.fold<int>(0, (sum, m) => sum + (m.fileSize ?? 0));

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name ?? 'Shared'),
              if (total > 0)
                Text(
                  '${formatBytes(total)} on this device',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ),
          bottom: TabBar(
            tabs: [
              Tab(text: _count('Media', split.media.length)),
              Tab(text: _count('Files', split.files.length)),
              Tab(text: _count('Voice', split.voice.length)),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _Grouped(
              items: split.media,
              empty: 'No photos or videos yet',
              emptyIcon: Icons.photo_library_outlined,
              emptyMessage:
                  'Photos and videos you send or receive in '
                  'this chat show here.',
              grid: true,
              itemBuilder: (m) => MediaTile(
                msg: m,
                onTap: () => openAttachment(context, m, split.media),
              ),
            ),
            _Grouped(
              items: split.files,
              empty: 'No files yet',
              emptyIcon: Icons.folder_outlined,
              emptyMessage:
                  'Documents and other files from this chat '
                  'show here.',
              itemBuilder: (m) => _FileTile(
                msg: m,
                onTap: () => openAttachment(context, m, split.files),
              ),
            ),
            _Grouped(
              items: split.voice,
              empty: 'No voice notes yet',
              emptyIcon: Icons.mic_none_rounded,
              emptyMessage: 'Voice notes from this chat show here.',
              itemBuilder: (m) => _VoiceTile(msg: m),
            ),
          ],
        ),
      ),
    );
  }

  static String _count(String label, int n) => n == 0 ? label : '$label ($n)';
}

/// A chat's attachments sorted into the gallery's tabs. Only attachments
/// that can be opened (sent, or fully received) are listed.
class GalleryItems {
  const GalleryItems._(this.media, this.files, this.voice);

  factory GalleryItems.of(List<MessageRow> shared) {
    final media = <MessageRow>[];
    final files = <MessageRow>[];
    final voice = <MessageRow>[];
    for (final m in shared) {
      if (!isAttachmentReady(m) || m.filePath == null) continue;
      switch (m.kind) {
        case MessageKind.image || MessageKind.video:
          media.add(m);
        case MessageKind.audio:
          voice.add(m);
        case MessageKind.file:
          files.add(m);
        case _:
          break;
      }
    }
    return GalleryItems._(media, files, voice);
  }

  final List<MessageRow> media;
  final List<MessageRow> files;
  final List<MessageRow> voice;
}

/// [items] (newest first) under month headings, as a grid or a list.
class _Grouped extends StatelessWidget {
  const _Grouped({
    required this.items,
    required this.empty,
    required this.emptyIcon,
    required this.emptyMessage,
    required this.itemBuilder,
    this.grid = false,
  });

  final List<MessageRow> items;
  final String empty;
  final IconData emptyIcon;
  final String emptyMessage;
  final bool grid;
  final Widget Function(MessageRow) itemBuilder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (items.isEmpty) {
      return EmptyState(icon: emptyIcon, title: empty, message: emptyMessage);
    }
    final groups = <String, List<MessageRow>>{};
    for (final m in items) {
      groups.putIfAbsent(formatMonth(m.createdAt), () => []).add(m);
    }
    return CustomScrollView(
      slivers: [
        for (final MapEntry(key: month, value: group) in groups.entries) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                Spacing.l,
                Spacing.l,
                Spacing.l,
                Spacing.s,
              ),
              child: Text(
                month,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          ),
          if (grid)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
              sliver: SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 140,
                  mainAxisSpacing: Spacing.xs,
                  crossAxisSpacing: Spacing.xs,
                ),
                itemCount: group.length,
                itemBuilder: (_, i) => itemBuilder(group[i]),
              ),
            )
          else
            SliverList.builder(
              itemCount: group.length,
              itemBuilder: (_, i) => itemBuilder(group[i]),
            ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: Spacing.xl)),
      ],
    );
  }
}

class _FileTile extends StatelessWidget {
  const _FileTile({required this.msg, required this.onTap});

  final MessageRow msg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(fileIconFor(msg.fileName)),
    title: Text(
      msg.fileName ?? 'File',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    subtitle: Text(
      [
        if (msg.fileSize != null) formatBytes(msg.fileSize!),
        msg.outgoing ? 'Sent' : 'Received',
        formatListTime(msg.createdAt),
      ].join(' · '),
    ),
    onTap: onTap,
  );
}

class _VoiceTile extends StatelessWidget {
  const _VoiceTile({required this.msg});

  final MessageRow msg;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.l,
        vertical: Spacing.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${msg.outgoing ? 'You' : 'Them'} · '
            '${formatListTime(msg.createdAt)}',
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          AudioPlayerWidget(
            peerId: msg.peerId,
            filePath: msg.filePath!,
            isMe: msg.outgoing,
            color: theme.colorScheme.primary,
          ),
        ],
      ),
    );
  }
}
