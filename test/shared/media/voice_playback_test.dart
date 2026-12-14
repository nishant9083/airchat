import 'dart:async';

import 'package:airchat/shared/media/audio_player.dart';
import 'package:airchat/shared/media/voice_playback.dart';
import 'package:airchat/shared/media/waveform.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Records what the chat's player was asked to do.
class FakeVoiceEngine implements VoiceEngine {
  FakeVoiceEngine({this.broken = const {}});

  /// Files that fail to open.
  final Set<String> broken;
  final opened = <String>[];
  bool isPlaying = false;
  bool disposed = false;

  final _position = StreamController<Duration>.broadcast();
  final _duration = StreamController<Duration>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  final _completed = StreamController<bool>.broadcast();

  @override
  Stream<Duration> get position => _position.stream;
  @override
  Stream<Duration> get duration => _duration.stream;
  @override
  Stream<bool> get playing => _playing.stream;
  @override
  Stream<bool> get completed => _completed.stream;

  void _setPlaying(bool value) {
    isPlaying = value;
    _playing.add(value);
  }

  @override
  Future<void> open(String path) async {
    if (broken.contains(path)) throw Exception('unreadable');
    opened.add(path);
    _setPlaying(false);
    _duration.add(const Duration(seconds: 30));
  }

  @override
  Future<void> play() async => _setPlaying(true);
  @override
  Future<void> pause() async => _setPlaying(false);
  @override
  Future<void> seek(Duration to) async => _position.add(to);
  @override
  Future<void> dispose() async {
    disposed = true;
    isPlaying = false;
    await Future.wait([
      _position.close(),
      _duration.close(),
      _playing.close(),
      _completed.close(),
    ]);
  }
}

void main() {
  group('VoicePlayback', () {
    late FakeVoiceEngine engine;
    late ProviderContainer container;
    late ProviderSubscription<VoicePlaybackState> keepAlive;
    final provider = voicePlaybackProvider('bob');

    setUp(() {
      engine = FakeVoiceEngine(broken: {'bad.wav'});
      container = ProviderContainer(
        overrides: [voiceEngineFactoryProvider.overrideWithValue(() => engine)],
      );
      keepAlive = container.listen(provider, (_, _) {});
    });

    tearDown(() => container.dispose());

    VoicePlaybackState state() => container.read(provider);
    VoicePlayback playback() => container.read(provider.notifier);

    test('plays a note, and pauses it on a second tap', () async {
      await playback().toggle('a.wav');
      expect(state().path, 'a.wav');
      expect(state().playing, isTrue);
      expect(state().duration, const Duration(seconds: 30));

      await playback().toggle('a.wav');
      expect(state().playing, isFalse);
      expect(state().path, 'a.wav', reason: 'stays loaded, paused');
      expect(engine.opened, ['a.wav'], reason: 'not reopened');
    });

    test('starting another note stops the first: one at a time', () async {
      await playback().toggle('a.wav');
      await playback().toggle('b.wav');
      expect(engine.opened, ['a.wav', 'b.wav']);
      expect(state().path, 'b.wav');
      expect(state().playing, isTrue);
    });

    test('seeking a note that is not loaded loads it, paused', () async {
      await playback().toggle('a.wav');
      await playback().seek('b.wav', const Duration(seconds: 5));
      expect(state().path, 'b.wav');
      expect(state().position, const Duration(seconds: 5));
      expect(state().playing, isFalse);
    });

    test('a file that cannot be opened is marked and not retried', () async {
      await playback().toggle('bad.wav');
      expect(state().failed, {'bad.wav'});
      expect(state().path, isNull);
      await playback().toggle('bad.wav');
      expect(engine.opened, isEmpty);
    });

    test('nobody listening (chat left) disposes the player', () async {
      await playback().toggle('a.wav');
      keepAlive.close();
      await container.pump();
      expect(engine.disposed, isTrue);
    });
  });

  group('in a scrolling list', () {
    late FakeVoiceEngine engine;

    Future<void> pumpList(WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            voiceEngineFactoryProvider.overrideWithValue(() => engine),
            voiceInfoProvider.overrideWith((ref, path) async => null),
          ],
          child: MaterialApp(
            home: Scaffold(
              // Stands in for the chat screen, which listens the same way.
              body: Consumer(
                builder: (context, ref, _) {
                  ref.listen(voicePlaybackProvider('bob'), (_, _) {});
                  return ListView.builder(
                    itemCount: 60,
                    itemBuilder: (_, i) => i == 0
                        ? const AudioPlayerWidget(
                            peerId: 'bob',
                            filePath: 'note.wav',
                            isMe: false,
                            color: Colors.black,
                          )
                        : SizedBox(height: 80, child: Text('message $i')),
                  );
                },
              ),
            ),
          ),
        ),
      );
    }

    setUp(() => engine = FakeVoiceEngine());

    testWidgets('keeps playing when the note scrolls out of view', (
      tester,
    ) async {
      await pumpList(tester);
      // Started through the chat's player, as the play button does; a real
      // tap leaves the list holding on to the tapped item for a while,
      // which would hide the bug this test is for.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ListView)),
      );
      await container
          .read(voicePlaybackProvider('bob').notifier)
          .toggle('note.wav');
      await tester.pump();
      expect(engine.isPlaying, isTrue);
      expect(find.byTooltip('Pause'), findsOneWidget);

      // Far enough that the list drops the note's bubble.
      await tester.drag(find.byType(ListView), const Offset(0, -3000));
      // A few frames: Riverpod disposes an unwatched provider a frame or
      // so later, and that is what used to stop the note.
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        find.byType(AudioPlayerWidget, skipOffstage: false),
        findsNothing,
        reason: 'the list has really dropped the bubble',
      );
      expect(engine.isPlaying, isTrue);
      expect(engine.disposed, isFalse);

      // Back again: the new bubble shows it still playing.
      await tester.drag(find.byType(ListView), const Offset(0, 6000));
      await tester.pump();
      expect(find.byTooltip('Pause'), findsOneWidget);
    });

    testWidgets('leaving the screen stops it', (tester) async {
      await pumpList(tester);
      await tester.tap(find.byTooltip('Play'));
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(engine.disposed, isTrue);
    });
  });
}
