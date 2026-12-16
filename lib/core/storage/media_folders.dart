import 'package:path/path.dart' as p;

/// The folders media is kept in, inside the app's files folder
/// ([getAirChatFilesDir]), like other messengers do:
///
/// ```text
/// Media/
///   AirChat Images/        received photos and GIFs (shown in the gallery)
///   AirChat Images/Sent/   copies of photos you sent (hidden)
///   AirChat Video/ (+ Sent/)
///   AirChat Audio/ (+ Sent/)
///   AirChat Voice Notes/ (+ Sent/)   hidden from music players
///   AirChat Documents/ (+ Sent/)
///   AirChat Stickers/ (+ Sent/)      hidden
/// ```
///
/// See docs/data/storage.md#media-folders.
enum MediaFolder {
  images('AirChat Images', galleryMedia: true),
  video('AirChat Video', galleryMedia: true),
  audio('AirChat Audio'),
  voiceNotes('AirChat Voice Notes', alwaysHidden: true),
  documents('AirChat Documents'),
  stickers('AirChat Stickers', alwaysHidden: true);

  const MediaFolder(
    this.folderName, {
    this.galleryMedia = false,
    this.alwaysHidden = false,
  });

  final String folderName;

  /// Photos and videos: shown in the phone's gallery unless the user turned
  /// that off.
  final bool galleryMedia;

  /// Never shown by gallery or music apps (Android `.nomedia`).
  final bool alwaysHidden;

  /// The folder, relative to the app's files folder.
  String path({bool sent = false}) =>
      p.join('Media', folderName, sent ? 'Sent' : null);

  /// Where a file of [kind] goes: `image`, `video`, `audio`, `sticker` or
  /// anything else (a document), as sent in a file offer or a message
  /// kind's name. Audio named like a voice note goes with voice notes.
  static MediaFolder of(String kind, {String fileName = ''}) => switch (kind) {
    'image' => images,
    'video' => video,
    'sticker' => stickers,
    'audio' when isVoiceNoteName(fileName) => voiceNotes,
    'audio' => audio,
    _ => documents,
  };
}

/// The file name voice notes are recorded under (and sent with), so the
/// other device files them with voice notes too.
String voiceNoteFileName(DateTime at) {
  String two(int n) => n.toString().padLeft(2, '0');
  return 'Voice note ${at.year}-${two(at.month)}-${two(at.day)} '
      '${two(at.hour)}.${two(at.minute)}.${two(at.second)}.wav';
}

/// Whether [fileName] is a voice note's: ours, or the `audio_<ms>.wav` names
/// AirChat 1.x used.
bool isVoiceNoteName(String fileName) {
  final name = p.basename(fileName);
  return name.startsWith('Voice note ') ||
      RegExp(r'^audio_\d+\.(wav|m4a|aac|ogg|opus)$').hasMatch(name);
}
