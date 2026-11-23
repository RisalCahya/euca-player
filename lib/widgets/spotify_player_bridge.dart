import 'package:flutter/foundation.dart';

import '../services/spotify_service.dart';

class SpotifyUniversalPlayback {
  const SpotifyUniversalPlayback({
    required this.isConnected,
    required this.isPremium,
    required this.playback,
    required this.device,
    required this.isBusy,
    required this.error,
    this.volumePercentOverride,
  });

  const SpotifyUniversalPlayback.empty()
    : isConnected = false,
      isPremium = false,
      playback = null,
      device = null,
      isBusy = false,
      error = null,
      volumePercentOverride = null;

  final bool isConnected;
  final bool isPremium;
  final SpotifyPlaybackState? playback;
  final SpotifyDevice? device;
  final bool isBusy;
  final String? error;
  final int? volumePercentOverride;

  SpotifyTrack? get track => playback?.track;
  bool get isPlaying => playback?.isPlaying ?? false;
  bool get canControl =>
      isConnected &&
      isPremium &&
      device?.id != null &&
      device?.isRestricted != true &&
      track != null &&
      !isBusy;
  bool get canChangeVolume =>
      isConnected &&
      isPremium &&
      device?.id != null &&
      device?.isRestricted != true &&
      volumePercent != null &&
      !isBusy;
  int? get volumePercent => volumePercentOverride ?? device?.volumePercent;

  int get progressMs {
    final state = playback;
    final duration = state?.track?.durationMs ?? 0;
    if (state == null || duration <= 0) return 0;
    final progress = state.isPlaying
        ? state.progressMs +
              DateTime.now().difference(state.fetchedAt).inMilliseconds
        : state.progressMs;
    return progress.clamp(0, duration);
  }
}

class SpotifyPlayerBridge extends ChangeNotifier {
  SpotifyUniversalPlayback _playback = const SpotifyUniversalPlayback.empty();

  SpotifyUniversalPlayback get playback => _playback;

  Future<void> Function()? onTogglePlayback;
  Future<void> Function()? onPrevious;
  Future<void> Function()? onNext;
  Future<void> Function(int positionMs)? onSeek;
  void Function(int volumePercent)? onVolumeChanged;
  VoidCallback? onSourceActivated;

  void publish(SpotifyUniversalPlayback playback) {
    _playback = playback;
    notifyListeners();
  }

  void activateSource() => onSourceActivated?.call();

  void clearCommands() {
    onTogglePlayback = null;
    onPrevious = null;
    onNext = null;
    onSeek = null;
    onVolumeChanged = null;
    onSourceActivated = null;
  }
}
