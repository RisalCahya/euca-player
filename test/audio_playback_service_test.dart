import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

import 'package:euca_player/models/track.dart';
import 'package:euca_player/services/audio_playback_service.dart';

class _FailingAudioPlayer extends AudioPlayer {
  @override
  bool get playing => false;

  @override
  Future<Duration?> setAudioSources(
    List<AudioSource> audioSources, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
    ShuffleOrder? shuffleOrder,
  }) async => null;

  @override
  Future<void> play() async {
    throw PlayerException(1, 'Injected playback failure', null);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('previous replays only when playback is over three seconds', () {
    expect(
      AudioPlaybackService.shouldRestartCurrentTrack(
        const Duration(milliseconds: 3001),
      ),
      isTrue,
    );
    expect(
      AudioPlaybackService.shouldRestartCurrentTrack(
        const Duration(seconds: 3),
      ),
      isFalse,
    );
    expect(
      AudioPlaybackService.shouldRestartCurrentTrack(Duration.zero),
      isFalse,
    );
  });

  test('repeat mode cycles off, all, one, then off', () {
    expect(AudioPlaybackService.nextLoopMode(LoopMode.off), LoopMode.all);
    expect(AudioPlaybackService.nextLoopMode(LoopMode.all), LoopMode.one);
    expect(AudioPlaybackService.nextLoopMode(LoopMode.one), LoopMode.off);
  });

  test('playQueue propagates Future playback errors to its caller', () async {
    final service = AudioPlaybackService(player: _FailingAudioPlayer());
    const track = Track(
      path: 'music/song.mp3',
      title: 'Song',
      artist: 'Artist',
      album: 'Album',
    );

    await expectLater(
      service.playQueue([track], 0),
      throwsA(isA<PlayerException>()),
    );
    await service.dispose();
  });

  test(
    'togglePlayback propagates Future playback errors to its caller',
    () async {
      final service = AudioPlaybackService(player: _FailingAudioPlayer());

      await expectLater(
        service.togglePlayback(),
        throwsA(isA<PlayerException>()),
      );
      await service.dispose();
    },
  );
}
