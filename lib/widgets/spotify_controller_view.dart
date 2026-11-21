import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';

import '../services/spotify_service.dart';

const Color _spotifyLime = Color(0xFFB9F66A);

class SpotifyControllerView extends StatefulWidget {
  const SpotifyControllerView({super.key, required this.service});

  final SpotifyService service;

  @override
  State<SpotifyControllerView> createState() => _SpotifyControllerViewState();
}

class _SpotifyControllerViewState extends State<SpotifyControllerView>
    with WidgetsBindingObserver {
  static const _pollInterval = Duration(seconds: 15);
  static const _volumeDebounceDelay = Duration(milliseconds: 400);

  SpotifyAccount? _account;
  List<SpotifyDevice> _devices = const [];
  SpotifyPlaybackState? _playback;
  String? _selectedDeviceId;
  String? _connectionError;
  String? _devicesError;
  String? _playbackError;
  String? _controlError;
  bool _isLoadingSession = true;
  bool _isConnecting = false;
  bool _isDisconnecting = false;
  bool _isRefreshingDevices = false;
  bool _isRefreshingPlayback = false;
  bool _isRunningCommand = false;
  bool _isAppResumed = true;
  bool _devicesRefreshQueued = false;
  bool _playbackRefreshQueued = false;
  int? _seekDraft;
  int? _volumeDraft;
  Duration? _nextPollDelay;
  int _lifecycleGeneration = 0;
  int _playbackStateGeneration = 0;
  int _deviceListGeneration = 0;
  String? _playbackDeviceId;
  Timer? _pollTimer;
  Timer? _progressTimer;
  Timer? _volumeDebounceTimer;
  int? _pendingVolume;
  bool _isSendingVolume = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_restoreSession());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    _progressTimer?.cancel();
    _volumeDebounceTimer?.cancel();
    super.dispose();
  }

  bool get _isPageActive => mounted && _isAppResumed;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isResumed = state == AppLifecycleState.resumed;
    if (_isAppResumed == isResumed) {
      return;
    }

    _isAppResumed = isResumed;
    _lifecycleGeneration++;
    if (!isResumed) {
      _pollTimer?.cancel();
      _pollTimer = null;
      _progressTimer?.cancel();
      _progressTimer = null;
      return;
    }

    if (_account != null) {
      unawaited(_refreshDashboardOnResume());
    } else if (!_isLoadingSession) {
      unawaited(_restoreSession());
    }
  }

  Future<void> _refreshDashboardOnResume() async {
    await _loadDashboard();
    _schedulePoll();
  }

  Future<void> _restoreSession() async {
    setState(() {
      _isLoadingSession = true;
      _connectionError = null;
    });
    try {
      final account = await widget.service.restoreSession();
      if (!mounted) {
        return;
      }
      setState(() => _account = account);
      _clearError('connection');
      if (account != null && _isPageActive) {
        await _loadDashboard();
        _schedulePoll();
      }
    } on SpotifyServiceException catch (error) {
      _showError(error, source: 'connection');
    } finally {
      if (mounted) {
        setState(() => _isLoadingSession = false);
      }
    }
  }

  Future<void> _connect() async {
    setState(() {
      _isConnecting = true;
      _connectionError = null;
    });
    try {
      final account = await widget.service.connect();
      if (!mounted) {
        return;
      }
      setState(() => _account = account);
      _clearError('connection');
      await _loadDashboard();
      _schedulePoll();
    } on SpotifyServiceException catch (error) {
      _showError(error, source: 'connection');
    } finally {
      if (mounted) {
        setState(() => _isConnecting = false);
      }
    }
  }

  Future<void> _disconnect() async {
    _pollTimer?.cancel();
    _pollTimer = null;
    _playbackStateGeneration++;
    _deviceListGeneration++;
    _playbackRefreshQueued = false;
    _devicesRefreshQueued = false;
    _volumeDebounceTimer?.cancel();
    _volumeDebounceTimer = null;
    _pendingVolume = null;
    setState(() {
      _isDisconnecting = true;
      _connectionError = null;
    });
    try {
      await widget.service.disconnect();
      _pollTimer?.cancel();
      _pollTimer = null;
      _progressTimer?.cancel();
      _progressTimer = null;
      if (mounted) {
        setState(() {
          _account = null;
          _devices = const [];
          _playback = null;
          _playbackDeviceId = null;
          _selectedDeviceId = null;
          _seekDraft = null;
          _volumeDraft = null;
          _connectionError = null;
          _devicesError = null;
          _playbackError = null;
          _controlError = null;
        });
      }
    } on SpotifyServiceException catch (error) {
      _showError(error, source: 'connection');
    } finally {
      if (mounted) {
        setState(() => _isDisconnecting = false);
        _schedulePoll();
      }
    }
  }

  Future<void> _loadDashboard() async {
    if (!_isPageActive || _isDisconnecting) {
      return;
    }
    final account = _account;
    if (account == null) {
      return;
    }
    if (!account.isPremium) {
      setState(() {
        _devices = const [];
        _playback = null;
      });
      return;
    }
    await Future.wait([_refreshDevices(), _refreshPlayback()]);
  }

  Future<void> _refreshDevices() async {
    if (!_isPageActive || _isDisconnecting || _account?.isPremium != true) {
      return;
    }
    if (_isRefreshingDevices) {
      _devicesRefreshQueued = true;
      return;
    }
    _isRefreshingDevices = true;
    final lifecycleGeneration = _lifecycleGeneration;
    final deviceListGeneration = _deviceListGeneration;
    setState(() {
      _devicesError = null;
    });
    try {
      final devices = await widget.service.getDevices();
      if (!_isPageActive ||
          lifecycleGeneration != _lifecycleGeneration ||
          deviceListGeneration != _deviceListGeneration) {
        return;
      }
      final activeDevice = devices
          .where((device) => device.isActive)
          .firstOrNull;
      final playbackDevice = devices
          .where((device) => device.id == _playbackDeviceId)
          .firstOrNull;
      final preferredDeviceId =
          playbackDevice?.id ?? _playbackDeviceId ?? activeDevice?.id;
      setState(() {
        _devices = devices;
        if (preferredDeviceId != null) {
          _selectedDeviceId = preferredDeviceId;
        } else if (!devices.any((device) => device.id == _selectedDeviceId)) {
          _selectedDeviceId = null;
        }
        if (_pendingVolume == null &&
            _volumeDebounceTimer == null &&
            !_isSendingVolume) {
          _volumeDraft = null;
        }
        _devicesError = null;
      });
    } on SpotifyServiceException catch (error) {
      if (_isPageActive &&
          lifecycleGeneration == _lifecycleGeneration &&
          deviceListGeneration == _deviceListGeneration) {
        _showError(error, source: 'devices');
      }
    } finally {
      _isRefreshingDevices = false;
      if (mounted) {
        setState(() {});
      }
      if (_devicesRefreshQueued && _isPageActive) {
        _devicesRefreshQueued = false;
        unawaited(_refreshDevices());
      }
    }
  }

  Future<void> _refreshPlayback() async {
    if (!_isPageActive || _isDisconnecting || _account?.isPremium != true) {
      return;
    }
    if (_isRefreshingPlayback) {
      _playbackRefreshQueued = true;
      return;
    }
    _isRefreshingPlayback = true;
    _playbackRefreshQueued = false;
    final lifecycleGeneration = _lifecycleGeneration;
    final playbackStateGeneration = _playbackStateGeneration;
    setState(() {});
    try {
      final playback = await widget.service.getPlaybackState();
      if (!_isPageActive ||
          lifecycleGeneration != _lifecycleGeneration ||
          playbackStateGeneration != _playbackStateGeneration) {
        return;
      }
      final playbackDeviceId = playback?.device?.id;
      final deviceChanged =
          playbackDeviceId != null &&
          _playbackDeviceId != null &&
          playbackDeviceId != _playbackDeviceId;
      setState(() {
        _playback = playback;
        _playbackDeviceId = playbackDeviceId;
        if (playbackDeviceId != null) {
          _selectedDeviceId = playbackDeviceId;
        }
        _seekDraft = null;
        _playbackError = null;
      });
      _updateProgressTicker();
      _nextPollDelay = _pollInterval;
      if (deviceChanged) {
        unawaited(_refreshDevices());
      }
    } on SpotifyServiceException catch (error) {
      if (_isPageActive &&
          lifecycleGeneration == _lifecycleGeneration &&
          playbackStateGeneration == _playbackStateGeneration) {
        _showError(error, source: 'playback');
        _nextPollDelay = error is SpotifyApiException && error.statusCode == 429
            ? Duration(seconds: math.max(error.retryAfterSeconds ?? 30, 1))
            : _pollInterval;
      }
    } finally {
      _isRefreshingPlayback = false;
      if (mounted) {
        setState(() {});
      }
      if (_playbackRefreshQueued && _isPageActive) {
        _playbackRefreshQueued = false;
        unawaited(_refreshPlayback());
      }
    }
  }

  void _schedulePoll() {
    _pollTimer?.cancel();
    if (!_isPageActive || _isDisconnecting || _account?.isPremium != true) {
      return;
    }
    _pollTimer = Timer(_nextPollDelay ?? _pollInterval, () async {
      if (!_isPageActive) {
        return;
      }
      if (_isRunningCommand) {
        _schedulePoll();
        return;
      }
      await _refreshPlayback();
      if (_isPageActive) {
        _schedulePoll();
      }
    });
  }

  void _updateProgressTicker() {
    if (_playback?.isPlaying == true) {
      _progressTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) {
          setState(() {});
        }
      });
    } else {
      _progressTimer?.cancel();
      _progressTimer = null;
    }
  }

  void _showError(SpotifyServiceException error, {required String source}) {
    if (!mounted) {
      return;
    }
    var message = error.message;
    if (error is SpotifyApiException && error.statusCode == 404) {
      message =
          'No active Spotify playback device was found. Open Spotify on a '
          'device, then refresh the device list.';
    } else if (error is SpotifyApiException && error.statusCode == 403) {
      if (_account?.isPremium != true) {
        message = 'Spotify Premium is required for playback control.';
      } else if (error.message.toLowerCase().contains('restriction violated')) {
        message =
            '${error.message} Spotify may restrict this action for the '
            'current track or device. Refresh devices or try another '
            'playback context.';
      }
    } else if (error is SpotifyApiException && error.statusCode == 429) {
      final retryAfter = error.retryAfterSeconds;
      _nextPollDelay = Duration(seconds: math.max(retryAfter ?? 30, 1));
      message = retryAfter == null
          ? 'Spotify is rate limiting requests. Retrying shortly.'
          : 'Spotify is rate limiting requests. Retrying in $retryAfter '
                'seconds.';
    }
    setState(() {
      if (source == 'connection') {
        _connectionError = message;
      } else if (source == 'devices') {
        _devicesError = message;
      } else if (source == 'playback') {
        _playbackError = message;
      } else {
        _controlError = message;
      }
    });
    if (error is SpotifyApiException &&
        error.statusCode == 429 &&
        _account?.isPremium == true) {
      _schedulePoll();
    }
  }

  void _clearError(String source) {
    if (!mounted) {
      return;
    }
    setState(() {
      if (source == 'connection') {
        _connectionError = null;
      } else if (source == 'devices') {
        _devicesError = null;
      } else if (source == 'playback') {
        _playbackError = null;
      } else {
        _controlError = null;
      }
    });
  }

  String? get _visibleError =>
      _connectionError ?? _controlError ?? _devicesError ?? _playbackError;

  SpotifyDevice? get _targetDevice {
    for (final device in _devices) {
      if (device.id == _selectedDeviceId) {
        return device;
      }
    }
    final playbackDevice = _playback?.device;
    if (playbackDevice?.id != null) {
      return playbackDevice;
    }
    return _devices.where((device) => device.isActive).firstOrNull;
  }

  bool get _controlsEnabled =>
      _account?.isPremium == true &&
      _targetDevice?.id != null &&
      _targetDevice?.isRestricted != true &&
      !_isDisconnecting &&
      !_isRunningCommand;

  int get _progressMs {
    final playback = _playback;
    final track = playback?.track;
    if (_seekDraft != null) {
      return _seekDraft!;
    }
    if (playback == null || track == null) {
      return 0;
    }
    final current = playback.isPlaying
        ? playback.progressMs +
              DateTime.now().difference(playback.fetchedAt).inMilliseconds
        : playback.progressMs;
    return current.clamp(0, track.durationMs);
  }

  Future<void> _transferTo(SpotifyDevice device) async {
    final id = device.id;
    if (!_controlsEnabled || id == null || id.isEmpty || device.isRestricted) {
      return;
    }
    _playbackStateGeneration++;
    _deviceListGeneration++;
    setState(() {
      _isRunningCommand = true;
      _controlError = null;
    });
    try {
      await widget.service.transferPlayback(
        id,
        play: _playback?.isPlaying ?? false,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _selectedDeviceId = id;
        _playbackDeviceId = id;
      });
      _clearError('control');
      await _loadDashboard();
    } on SpotifyServiceException catch (error) {
      _showError(error, source: 'control');
    } finally {
      if (mounted) {
        setState(() => _isRunningCommand = false);
        _schedulePoll();
      }
    }
  }

  Future<void> _runCommand(
    Future<void> Function(String? deviceId) command, {
    bool refreshDevices = false,
  }) async {
    if (!_controlsEnabled) {
      return;
    }
    _playbackStateGeneration++;
    setState(() {
      _isRunningCommand = true;
      _controlError = null;
    });
    try {
      await command(_targetDevice?.id);
      if (!mounted) {
        return;
      }
      _clearError('control');
      await _refreshPlayback();
      if (refreshDevices) {
        await _refreshDevices();
      }
    } on SpotifyServiceException catch (error) {
      _showError(error, source: 'control');
    } finally {
      if (mounted) {
        setState(() => _isRunningCommand = false);
        _schedulePoll();
      }
    }
  }

  Future<void> _seek(int positionMs) async {
    setState(() => _seekDraft = positionMs);
    await _runCommand(
      (deviceId) => widget.service.seekTo(positionMs, deviceId: deviceId),
    );
    if (mounted) {
      setState(() => _seekDraft = null);
    }
  }

  void _queueVolume(int volume) {
    setState(() {
      _volumeDraft = volume;
      _pendingVolume = volume;
    });
    _volumeDebounceTimer?.cancel();
    _volumeDebounceTimer = Timer(_volumeDebounceDelay, () {
      _volumeDebounceTimer = null;
      unawaited(_sendPendingVolume());
    });
  }

  Future<void> _sendPendingVolume() async {
    if (_isSendingVolume || _pendingVolume == null) {
      return;
    }

    final volume = _pendingVolume!;
    final deviceId = _targetDevice?.id;
    if (deviceId == null) {
      return;
    }

    _pendingVolume = null;
    _isSendingVolume = true;
    try {
      await widget.service.setVolume(volume, deviceId: deviceId);
      if (!mounted) {
        return;
      }
      _clearError('control');
      await _refreshDevices();
      if (mounted &&
          _pendingVolume == null &&
          _volumeDebounceTimer == null &&
          _volumeDraft == volume) {
        setState(() => _volumeDraft = null);
      }
    } on SpotifyServiceException catch (error) {
      if (mounted) {
        _showError(error, source: 'control');
        if (_pendingVolume == null &&
            _volumeDebounceTimer == null &&
            _volumeDraft == volume) {
          setState(() => _volumeDraft = null);
        }
      }
    } finally {
      _isSendingVolume = false;
      if (mounted && _pendingVolume != null && _volumeDebounceTimer == null) {
        unawaited(_sendPendingVolume());
      }
    }
  }

  String _formatTime(int milliseconds) {
    final totalSeconds = milliseconds ~/ 1000;
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  Widget _glassCard({
    required Widget child,
    EdgeInsets padding = const EdgeInsets.all(18),
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          width: double.infinity,
          padding: padding,
          decoration: BoxDecoration(
            color: const Color(0x331A3838),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _buildConnectionHeader() {
    final account = _account;
    final status = _isLoadingSession
        ? 'Checking Spotify connection...'
        : account == null
        ? 'Spotify is not connected'
        : 'Connected to Spotify';
    return Row(
      children: [
        const Icon(Icons.headphones_rounded, color: _spotifyLime, size: 28),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Spotify Controller',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              Text(
                status,
                key: const ValueKey('spotify-connection-status'),
                style: const TextStyle(color: Colors.white60, fontSize: 12),
              ),
            ],
          ),
        ),
        if (account == null)
          FilledButton.icon(
            key: const ValueKey('spotify-connect'),
            onPressed:
                widget.service.isConfigured &&
                    !_isLoadingSession &&
                    !_isConnecting
                ? _connect
                : null,
            icon: _isConnecting
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.black,
                    ),
                  )
                : const Icon(Icons.login_rounded, size: 18),
            label: const Text('Connect Spotify'),
            style: FilledButton.styleFrom(
              backgroundColor: _spotifyLime,
              foregroundColor: Colors.black,
            ),
          )
        else
          OutlinedButton.icon(
            key: const ValueKey('spotify-disconnect'),
            onPressed: _isDisconnecting ? null : _disconnect,
            icon: const Icon(Icons.logout_rounded, size: 18),
            label: const Text('Disconnect'),
          ),
      ],
    );
  }

  Widget _buildNowPlaying() {
    final playback = _playback;
    final track = playback?.track;
    final duration = track?.durationMs ?? 0;
    final activeDevice = _devices
        .where((device) => device.isActive)
        .firstOrNull;
    final deviceName = activeDevice?.name ?? playback?.device?.name;
    return _glassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Now Playing',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
              ),
              if (deviceName != null)
                Text(
                  deviceName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 116,
                  height: 116,
                  child: track?.artworkUrl == null
                      ? Container(
                          color: Colors.white.withValues(alpha: 0.05),
                          child: const Icon(
                            Icons.album_rounded,
                            color: Colors.white38,
                            size: 44,
                          ),
                        )
                      : Image.network(
                          track!.artworkUrl!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Container(
                            color: Colors.white.withValues(alpha: 0.05),
                            child: const Icon(
                              Icons.album_rounded,
                              color: Colors.white38,
                              size: 44,
                            ),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: track == null
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _isRefreshingPlayback
                                ? 'Loading playback...'
                                : 'Nothing is playing',
                            key: const ValueKey('spotify-nothing-playing'),
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            deviceName == null
                                ? 'Start Spotify on a device, then refresh.'
                                : 'Spotify is connected to $deviceName.',
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            track.artists.isEmpty
                                ? 'Unknown artist'
                                : track.artists.join(', '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            track.albumName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 11,
                            ),
                          ),
                          const SizedBox(height: 7),
                          Text(
                            playback!.isPlaying ? 'Playing' : 'Paused',
                            style: const TextStyle(
                              color: _spotifyLime,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (track == null || duration <= 0)
            const Text(
              'No track progress available',
              style: TextStyle(color: Colors.white38, fontSize: 11),
            )
          else ...[
            Slider(
              key: const ValueKey('spotify-seek'),
              value: _progressMs.toDouble().clamp(0, duration.toDouble()),
              max: duration.toDouble(),
              activeColor: _spotifyLime,
              inactiveColor: Colors.white24,
              onChanged: _controlsEnabled
                  ? (value) => setState(() => _seekDraft = value.round())
                  : null,
              onChangeEnd: _controlsEnabled
                  ? (value) => unawaited(_seek(value.round()))
                  : null,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _formatTime(_progressMs),
                    style: const TextStyle(color: Colors.white54, fontSize: 10),
                  ),
                  Text(
                    _formatTime(duration),
                    style: const TextStyle(color: Colors.white54, fontSize: 10),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildControls() {
    final targetDevice = _targetDevice;
    final volume = _volumeDraft ?? targetDevice?.volumePercent;
    return _glassCard(
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                key: const ValueKey('spotify-previous'),
                tooltip: 'Previous',
                onPressed: _controlsEnabled
                    ? () => unawaited(
                        _runCommand(
                          (id) => widget.service.skipToPrevious(deviceId: id),
                        ),
                      )
                    : null,
                icon: const Icon(Icons.skip_previous_rounded, size: 30),
              ),
              const SizedBox(width: 18),
              FilledButton(
                key: ValueKey(
                  _playback?.isPlaying == true
                      ? 'spotify-pause'
                      : 'spotify-play',
                ),
                onPressed: _controlsEnabled
                    ? () => unawaited(
                        _runCommand(
                          (id) => _playback?.isPlaying == true
                              ? widget.service.pause(deviceId: id)
                              : widget.service.play(deviceId: id),
                        ),
                      )
                    : null,
                style: FilledButton.styleFrom(
                  backgroundColor: _spotifyLime,
                  foregroundColor: Colors.black,
                  shape: const CircleBorder(),
                  padding: const EdgeInsets.all(14),
                ),
                child: Icon(
                  _playback?.isPlaying == true
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  size: 27,
                ),
              ),
              const SizedBox(width: 18),
              IconButton(
                key: const ValueKey('spotify-next'),
                tooltip: 'Next',
                onPressed: _controlsEnabled
                    ? () => unawaited(
                        _runCommand(
                          (id) => widget.service.skipToNext(deviceId: id),
                        ),
                      )
                    : null,
                icon: const Icon(Icons.skip_next_rounded, size: 30),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(Icons.volume_down_rounded, color: Colors.white54),
              Expanded(
                child: Slider(
                  key: const ValueKey('spotify-volume'),
                  value: (volume ?? 50).toDouble().clamp(0, 100),
                  max: 100,
                  activeColor: _spotifyLime,
                  inactiveColor: Colors.white24,
                  onChanged: _controlsEnabled && volume != null
                      ? (value) => _queueVolume(value.round())
                      : null,
                  onChangeEnd: _controlsEnabled && volume != null
                      ? (value) => _queueVolume(value.round())
                      : null,
                ),
              ),
              const Icon(Icons.volume_up_rounded, color: Colors.white54),
              const SizedBox(width: 8),
              Text(
                volume == null ? '--' : '$volume%',
                style: const TextStyle(color: Colors.white60, fontSize: 11),
              ),
            ],
          ),
          if (targetDevice?.isRestricted == true)
            const Text(
              'This Spotify device does not allow remote control.',
              style: TextStyle(color: Colors.white54, fontSize: 11),
            )
          else if (targetDevice?.volumePercent == null)
            const Text(
              'Volume control is unavailable for this device.',
              style: TextStyle(color: Colors.white54, fontSize: 11),
            ),
        ],
      ),
    );
  }

  Widget _buildDevices() {
    return _glassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Spotify Connect devices',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                key: const ValueKey('spotify-device-refresh'),
                tooltip: 'Refresh devices',
                onPressed: _isRefreshingDevices || _account?.isPremium != true
                    ? null
                    : _refreshDevices,
                icon: _isRefreshingDevices
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: _spotifyLime,
                        ),
                      )
                    : const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),
          if (_account?.isPremium != true)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Spotify Premium is required to use Connect playback controls.',
                style: TextStyle(color: Color(0xFFFFD180), fontSize: 11),
              ),
            )
          else if (_isRefreshingDevices && _devices.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Loading Spotify Connect devices...',
                style: TextStyle(color: Colors.white54, fontSize: 12),
              ),
            )
          else if (_devices.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'No Spotify Connect devices are online. Open Spotify on a '
                'device and refresh the list.',
                key: ValueKey('spotify-no-devices'),
                style: TextStyle(color: Colors.white54, fontSize: 12),
              ),
            )
          else ...[
            if (!_devices.any((device) => device.isActive))
              const Padding(
                padding: EdgeInsets.only(top: 4, bottom: 8),
                child: Text(
                  'No active device. Select a device to transfer playback.',
                  key: ValueKey('spotify-no-active-device'),
                  style: TextStyle(color: Color(0xFFFFD180), fontSize: 11),
                ),
              ),
            const SizedBox(height: 6),
            for (final device in _devices) _buildDeviceTile(device),
          ],
        ],
      ),
    );
  }

  Widget _buildDeviceTile(SpotifyDevice device) {
    final isSelected = device.id != null && device.id == _selectedDeviceId;
    final canTransfer =
        device.id != null && !device.isActive && !device.isRestricted;
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: isSelected
            ? _spotifyLime.withValues(alpha: 0.08)
            : Colors.white.withValues(alpha: 0.025),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isSelected
              ? _spotifyLime.withValues(alpha: 0.35)
              : Colors.white.withValues(alpha: 0.05),
        ),
      ),
      child: Row(
        children: [
          Icon(
            _deviceIcon(device.type),
            color: device.isActive ? _spotifyLime : Colors.white54,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  device.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 3),
                Text(
                  device.type,
                  style: const TextStyle(color: Colors.white54, fontSize: 10),
                ),
              ],
            ),
          ),
          if (device.isActive)
            const Padding(
              padding: EdgeInsets.only(right: 10),
              child: Text(
                'Active',
                style: TextStyle(color: _spotifyLime, fontSize: 10),
              ),
            ),
          if (device.isRestricted)
            const Padding(
              padding: EdgeInsets.only(right: 10),
              child: Text(
                'Restricted',
                style: TextStyle(color: Colors.white54, fontSize: 10),
              ),
            )
          else if (canTransfer)
            TextButton(
              key: ValueKey('spotify-transfer-${device.id}'),
              onPressed: _isRunningCommand
                  ? null
                  : () => unawaited(_transferTo(device)),
              child: const Text('Transfer'),
            )
          else if (isSelected)
            const Padding(
              padding: EdgeInsets.only(right: 8),
              child: Text(
                'Selected',
                style: TextStyle(color: Colors.white54, fontSize: 10),
              ),
            ),
        ],
      ),
    );
  }

  IconData _deviceIcon(String type) {
    switch (type.toLowerCase()) {
      case 'computer':
        return Icons.computer_rounded;
      case 'smartphone':
        return Icons.smartphone_rounded;
      case 'speaker':
        return Icons.speaker_rounded;
      case 'tv':
        return Icons.tv_rounded;
      case 'tablet':
        return Icons.tablet_rounded;
      default:
        return Icons.devices_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = _account;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        children: [
          _buildConnectionHeader(),
          if (account != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  account.displayName,
                  key: const ValueKey('spotify-account-name'),
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ),
            ),
          if (_visibleError != null)
            Container(
              key: const ValueKey('spotify-connection-error'),
              width: double.infinity,
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0x33FFB4AB),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _visibleError!,
                style: const TextStyle(color: Color(0xFFFFB4AB), fontSize: 11),
              ),
            ),
          if (_isLoadingSession && account == null)
            const Expanded(
              child: Center(
                child: CircularProgressIndicator(color: _spotifyLime),
              ),
            )
          else if (account == null)
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: _glassCard(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.headphones_rounded,
                          color: _spotifyLime,
                          size: 42,
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'Connect your Spotify account to control playback.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white70, fontSize: 13),
                        ),
                        if (!widget.service.isConfigured) ...[
                          const SizedBox(height: 12),
                          const Text(
                            'Configure --dart-define=SPOTIFY_CLIENT_ID=your_client_id.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white54,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            )
          else
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(top: 14, bottom: 10),
                child: Column(
                  children: [
                    _buildNowPlaying(),
                    const SizedBox(height: 12),
                    _buildControls(),
                    const SizedBox(height: 12),
                    _buildDevices(),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

extension<T> on Iterable<T> {
  T? get firstOrNull {
    final iterator = this.iterator;
    return iterator.moveNext() ? iterator.current : null;
  }
}
