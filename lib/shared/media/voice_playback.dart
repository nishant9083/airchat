import 'dart:async';
import 'dart:developer';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

/// What plays voice notes: media_kit in the app, a fake in tests.
abstract class VoiceEngine {
  Stream<Duration> get position;
  Stream<Duration> get duration;
  Stream<bool> get playing;
  Stream<bool> get completed;

  /// Loads [path], paused at the start; replaces whatever was loaded.
  Future<void> open(String path);
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration to);
  Future<void> dispose();
}

class MediaKitVoiceEngine implements VoiceEngine {
  final Player _player = Player();

  @override
  Stream<Duration> get position => _player.stream.position;
  @override
  Stream<Duration> get duration => _player.stream.duration;
  @override
  Stream<bool> get playing => _player.stream.playing;
  @override
  Stream<bool> get completed => _player.stream.completed;

  @override
  Future<void> open(String path) => _player.open(Media(path), play: false);
  @override
  Future<void> play() => _player.play();
  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> seek(Duration to) => _player.seek(to);
  @override
  Future<void> dispose() => _player.dispose();
}

/// Makes the engine; overridden in tests.
final voiceEngineFactoryProvider = Provider<VoiceEngine Function()>(
  (ref) => MediaKitVoiceEngine.new,
);

/// The voice note loaded in a chat, if any, and where it is.
class VoicePlaybackState {
  const VoicePlaybackState({
    this.path,
    this.position = Duration.zero,
    this.duration,
    this.playing = false,
    this.failed = const {},
  });

  /// File of the loaded note; null when none has been played yet.
  final String? path;
  final Duration position;

  /// From the player once loaded; the bubble falls back to the file's own.
  final Duration? duration;
  final bool playing;

  /// Files that could not be opened.
  final Set<String> failed;

  VoicePlaybackState copyWith({
    Duration? position,
    Duration? duration,
    bool? playing,
    Set<String>? failed,
  }) => VoicePlaybackState(
    path: path,
    position: position ?? this.position,
    duration: duration ?? this.duration,
    playing: playing ?? this.playing,
    failed: failed ?? this.failed,
  );
}

/// Plays the voice notes of one chat, one at a time.
///
/// It belongs to the chat, not to a bubble: the message list throws away
/// bubbles that scroll out of view, and a player inside one stopped with it.
/// The chat screen (and its media gallery) keep this alive by listening to
/// it; leaving the chat disposes it, which stops playback. Starting another
/// note stops the current one. The engine is only made on first play.
class VoicePlayback extends Notifier<VoicePlaybackState> {
  VoicePlayback(this.peerId);

  /// The chat this belongs to.
  final String peerId;

  VoiceEngine? _engine;
  final List<StreamSubscription<Object?>> _subs = [];

  /// Finishes when the current file is loaded.
  Future<void>? _opening;

  @override
  VoicePlaybackState build() {
    ref.onDispose(() {
      for (final s in _subs) {
        unawaited(s.cancel());
      }
      final engine = _engine;
      _engine = null;
      unawaited(engine?.dispose());
    });
    return const VoicePlaybackState();
  }

  VoiceEngine _ensureEngine() {
    final existing = _engine;
    if (existing != null) return existing;
    final engine = _engine = ref.read(voiceEngineFactoryProvider)();
    _subs
      ..add(engine.position.listen((p) => _update(position: p)))
      ..add(
        engine.duration.listen((d) {
          if (d > Duration.zero) _update(duration: d);
        }),
      )
      ..add(engine.playing.listen((p) => _update(playing: p)))
      ..add(
        engine.completed.listen((done) async {
          if (!done) return;
          // Back to the start, ready to play again.
          await engine.pause();
          await engine.seek(Duration.zero);
        }),
      );
    return engine;
  }

  void _update({Duration? position, Duration? duration, bool? playing}) {
    if (_engine == null || state.path == null) return;
    state = state.copyWith(
      position: position,
      duration: duration,
      playing: playing,
    );
  }

  /// Loads [path] unless it is the current note. False if it can't play.
  Future<bool> _load(String path) async {
    if (state.failed.contains(path)) return false;
    final engine = _ensureEngine();
    if (state.path == path) {
      await _opening;
      return !state.failed.contains(path);
    }
    if (state.playing) await engine.pause();
    state = VoicePlaybackState(path: path, failed: state.failed);
    final opening = _opening = engine.open(path);
    try {
      await opening;
    } catch (e) {
      log('Could not open $path: $e');
      if (state.path == path) {
        state = VoicePlaybackState(failed: {...state.failed, path});
      }
      return false;
    }
    return state.path == path;
  }

  /// Plays [path], or pauses it if it is the one playing.
  Future<void> toggle(String path) async {
    final engine = _ensureEngine();
    if (state.path == path && state.playing) {
      await engine.pause();
      return;
    }
    if (await _load(path)) await engine.play();
  }

  /// Moves [path] to [to], loading it (paused) if another note was current.
  Future<void> seek(String path, Duration to) async {
    if (!await _load(path)) return;
    state = state.copyWith(position: to);
    await _engine?.seek(to);
  }
}

/// One player per chat, keyed by the peer's id.
final voicePlaybackProvider = NotifierProvider.autoDispose
    .family<VoicePlayback, VoicePlaybackState, String>(VoicePlayback.new);
