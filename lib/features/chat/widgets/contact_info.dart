import 'dart:io';

import 'package:airchat/app/providers/connection_state_provider.dart';
import 'package:airchat/app/theme/tokens.dart';
import 'package:airchat/data/db/app_database.dart';
import 'package:airchat/data/providers.dart';
import 'package:airchat/features/chat/open_attachment.dart';
import 'package:airchat/features/chat/widgets/message_bubble.dart';
import 'package:airchat/features/chat/widgets/security_code_dialog.dart';
import 'package:airchat/shared/format/time_format.dart';
import 'package:airchat/shared/media/video_viewer.dart';
import 'package:airchat/shared/widgets/peer_avatar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Details about one contact: presence, security code and everything
/// shared in the chat. Shown in a side panel on wide windows and in a
/// drawer otherwise.
class ContactInfo extends ConsumerWidget {
  const ContactInfo({super.key, required this.peerId, this.onClose});

  final String peerId;

  /// Shows a close button in the header when set.
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final conn = ref.watch(connectionStateProvider);
    final peer = ref.watch(peerProvider(peerId)).value;
    final identity = ref.watch(peerIdentityProvider(peerId)).value;
    final shared =
        ref.watch(sharedMediaProvider(peerId)).value ?? const <MessageRow>[];
    final name = peer?.displayName ?? conn.discovered[peerId] ?? 'Unknown';
    final presence = conn.presenceOf(peerId);
    final media = [
      for (final m in shared)
        if ((m.kind == MessageKind.image || m.kind == MessageKind.video) &&
            isAttachmentReady(m))
          m,
    ];
    final files = [
      for (final m in shared)
        if (m.kind == MessageKind.file) m,
    ];

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(Spacing.xl),
            child: Column(
              children: [
                if (onClose != null)
                  Align(
                    alignment: Alignment.centerRight,
                    child: IconButton(
                      tooltip: 'Close',
                      icon: const Icon(Icons.close),
                      onPressed: onClose,
                    ),
                  ),
                PeerAvatar(name: name, presence: presence, radius: 44),
                const SizedBox(height: Spacing.l),
                Text(
                  name,
                  style: theme.textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: Spacing.xs),
                Text(
                  presence == Presence.offline && peer != null
                      ? formatLastSeen(peer.lastSeenAt)
                      : presence.label,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: ListTile(
            leading: Icon(
              identity?.verified ?? false
                  ? Icons.verified_user
                  : Icons.shield_outlined,
            ),
            title: const Text('Security code'),
            subtitle: Text(switch (identity) {
              null => 'Not exchanged yet',
              PeerIdentityRow(pendingKey: _?) => 'Changed: check it again',
              PeerIdentityRow(verified: true) => 'Verified',
              _ => 'Not verified',
            }),
            onTap: () =>
                showSecurityCodeDialog(context, peerId: peerId, name: name),
          ),
        ),
        const SliverToBoxAdapter(child: Divider()),
        _Header(title: 'Photos and videos', count: media.length),
        if (media.isEmpty)
          const _Empty(text: 'Nothing shared yet')
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 110,
                mainAxisSpacing: Spacing.xs,
                crossAxisSpacing: Spacing.xs,
              ),
              itemCount: media.length,
              itemBuilder: (context, i) => _MediaTile(
                msg: media[i],
                onTap: () => openAttachment(context, media[i], media),
              ),
            ),
          ),
        _Header(title: 'Files', count: files.length),
        if (files.isEmpty)
          const _Empty(text: 'No files yet')
        else
          SliverList.builder(
            itemCount: files.length,
            itemBuilder: (context, i) {
              final f = files[i];
              return ListTile(
                leading: Icon(fileIconFor(f.fileName)),
                title: Text(
                  f.fileName ?? 'File',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  [
                    if (f.fileSize != null) formatBytes(f.fileSize!),
                    formatListTime(f.createdAt),
                  ].join(' · '),
                ),
                enabled: isAttachmentReady(f),
                onTap: () => openAttachment(context, f, files),
              );
            },
          ),
        const SliverToBoxAdapter(child: SizedBox(height: Spacing.xl)),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.title, required this.count});

  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Spacing.l,
          Spacing.l,
          Spacing.l,
          Spacing.s,
        ),
        child: Text(
          count == 0 ? title : '$title · $count',
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.primary,
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ),
  );
}

class _MediaTile extends StatelessWidget {
  const _MediaTile({required this.msg, required this.onTap});

  final MessageRow msg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isVideo = msg.kind == MessageKind.video;
    return ClipRRect(
      borderRadius: Radii.smallAll,
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (isVideo)
                VideoThumbnailWidget(filePath: msg.filePath!)
              else
                Image.file(
                  File(msg.filePath!),
                  fit: BoxFit.cover,
                  cacheWidth: 240,
                  errorBuilder: (_, _, _) =>
                      const Icon(Icons.broken_image_outlined),
                ),
              if (isVideo)
                const Center(
                  child: Icon(
                    Icons.play_circle_fill,
                    color: Colors.white,
                    size: 32,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
