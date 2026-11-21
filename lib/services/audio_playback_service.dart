import 'package:just_audio/just_audio.dart';

import '../models/track.dart';

class AudioPlaybackService {
  AudioPlaybackService({AudioPlayer? player})
    : _player = player ?? AudioPlayer();

  final AudioPlayer _player;

  Stream<bool> get playingStream => _player.playingStream;

  Stream<Duration> get positionStream => _player.positionStream;

  Stream<Duration?> get durationStream => _player.durationStream;

  Stream<int?> get currentIndexStream => _player.currentIndexStream;

  Stream<bool> get shuffleModeEnabledStream => _player.shuffleModeEnabledStream;

  Stream<LoopMode> get loopModeStream => _player.loopModeStream;

  Stream<PlayerException> get errorStream => _player.errorStream;

  bool get isPlaying => _player.playing;

  LoopMode get loopMode => _player.loopMode;

  bool get shuffleModeEnabled => _player.shuffleModeEnabled;

  int? get currentIndex => _player.currentIndex;

  bool get hasNext => _player.hasNext;

  static const previousReplayThreshold = Duration(seconds: 3);

  static bool shouldRestartCurrentTrack(Duration position) =>
      position > previousReplayThreshold;

  static LoopMode nextLoopMode(LoopMode mode) => switch (mode) {
    LoopMode.off => LoopMode.all,
    LoopMode.all => LoopMode.one,
    LoopMode.one => LoopMode.off,
  };

  Future<void> playQueue(List<Track> tracks, int initialIndex) async {
    await _player.setAudioSources(
      tracks
          .map((track) => AudioSource.uri(Uri.file(track.path)))
          .toList(growable: false),
      initialIndex: initialIndex,
    );
    await _player.play();
  }

  Future<void> setVolume(double volume) => _player.setVolume(volume);

  Future<void> seek(Duration position) => _player.seek(position);

  Future<void> seekToNext() async {
    if (_player.hasNext) {
      await _player.seekToNext();
    }
  }

  Future<void> seekToPrevious() async {
    if (shouldRestartCurrentTrack(_player.position)) {
      await _player.seek(Duration.zero);
    } else {
      await _player.seekToPrevious();
    }
  }

  Future<void> toggleShuffle() async {
    if (_player.shuffleModeEnabled) {
      await _player.setShuffleModeEnabled(false);
    } else {
      await _player.shuffle();
      await _player.setShuffleModeEnabled(true);
    }
  }

  Future<void> cycleLoopMode() =>
      _player.setLoopMode(nextLoopMode(_player.loopMode));

  Future<void> togglePlayback() async {
    if (_player.playing) {
      await _player.pause();
    } else {
      await _player.play();
    }
  }

  Future<void> dispose() => _player.dispose();
}
