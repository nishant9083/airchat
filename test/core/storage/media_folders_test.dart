import 'package:airchat/core/storage/media_folders.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test('each kind has its folder', () {
    expect(MediaFolder.of('image'), MediaFolder.images);
    expect(MediaFolder.of('video'), MediaFolder.video);
    expect(MediaFolder.of('sticker'), MediaFolder.stickers);
    expect(MediaFolder.of('audio', fileName: 'song.mp3'), MediaFolder.audio);
    expect(MediaFolder.of('file'), MediaFolder.documents);
    // Anything a peer makes up is a document.
    expect(MediaFolder.of('system'), MediaFolder.documents);
  });

  test('voice notes are recognised by name, ours and 1.x', () {
    final ours = voiceNoteFileName(DateTime(2026, 12, 16, 9, 5, 7));
    expect(ours, 'Voice note 2026-12-16 09.05.07.wav');
    expect(MediaFolder.of('audio', fileName: ours), MediaFolder.voiceNotes);
    expect(
      MediaFolder.of('audio', fileName: '/x/audio_1734300000000.wav'),
      MediaFolder.voiceNotes,
    );
    expect(isVoiceNoteName('audio_book.wav'), isFalse);
  });

  test('paths', () {
    expect(MediaFolder.images.path(), p.join('Media', 'AirChat Images'));
    expect(
      MediaFolder.video.path(sent: true),
      p.join('Media', 'AirChat Video', 'Sent'),
    );
  });
}
