/// One photo or video in the media viewer.
class MediaItem {
  const MediaItem({
    required this.path,
    required this.id,
    this.video = false,
    this.outgoing = false,
    this.sentAt,
  });

  final String path;

  /// The message's id; ties the viewer's page to its bubble ([heroTag]).
  final String id;
  final bool video;

  /// Sent by this device ("You") rather than the peer.
  final bool outgoing;
  final DateTime? sentAt;

  String get heroTag => mediaHeroTag(id);
}

/// The Hero tag a chat bubble and the viewer share for message [id], so the
/// photo grows out of its bubble and flies back into it.
String mediaHeroTag(String id) => 'media:$id';
