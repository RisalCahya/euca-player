import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../design_system.dart';
import '../services/spotify_service.dart';
import 'spotify_player_bridge.dart';

const Color _spotifyLime = EucaColors.cyan;

enum _SpotifySection { nowPlaying, search, queue, recentlyPlayed }

class SpotifyControllerView extends StatefulWidget {
  const SpotifyControllerView({
    super.key,
    required this.service,
    this.isActive = true,
    this.playerBridge,
  });

  final SpotifyService service;
  final bool isActive;
  final SpotifyPlayerBridge? playerBridge;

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
  _SpotifySection _selectedSection = _SpotifySection.nowPlaying;
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounceTimer;
  int _searchGeneration = 0;
  (String, int)? _queuedSearch;
  bool _isSearchInFlight = false;
  bool _isSearching = false;
  SpotifySearchResults _searchResults = const SpotifySearchResults.empty();
  String? _searchError;
  SpotifyQueue _queue = const SpotifyQueue.empty();
  String? _queueError;
  bool _isRefreshingQueue = false;
  bool _queueRefreshQueued = false;
  bool _queueLoaded = false;
  int _queueGeneration = 0;
  List<SpotifyRecentlyPlayedTrack> _recentlyPlayed = const [];
  String? _recentlyPlayedError;
  bool _isRefreshingRecentlyPlayed = false;
  bool _recentlyPlayedLoaded = false;
  DateTime? _recentlyPlayedFetchedAt;
  int _recentlyPlayedGeneration = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _attachPlayerBridge();
    unawaited(_restoreSession());
  }

  @override
  void didUpdateWidget(covariant SpotifyControllerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playerBridge != widget.playerBridge) {
      oldWidget.playerBridge?.clearCommands();
      _attachPlayerBridge();
    }
    if (oldWidget.isActive == widget.isActive) {
      return;
    }
    _lifecycleGeneration++;
    if (!widget.isActive) {
      _stopPageActivity();
    } else if (_isAppResumed && _account != null) {
      unawaited(_refreshDashboardOnResume());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopPageActivity();
    _volumeDebounceTimer?.cancel();
    _searchDebounceTimer?.cancel();
    _searchController.dispose();
    widget.playerBridge?.clearCommands();
    super.dispose();
  }

  bool get _isPageActive => mounted && widget.isActive && _isAppResumed;

  void _stopPageActivity() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _progressTimer?.cancel();
    _progressTimer = null;
    _searchDebounceTimer?.cancel();
    _searchDebounceTimer = null;
    _queuedSearch = null;
  }

  void _attachPlayerBridge() {
    final bridge = widget.playerBridge;
    if (bridge == null) return;
    bridge
      ..onTogglePlayback = _universalTogglePlayback
      ..onPrevious = _universalPrevious
      ..onNext = _universalNext
      ..onSeek = _universalSeek
      ..onVolumeChanged = _queueVolume;
  }

  Future<void> _universalTogglePlayback() async {
    if (!_controlsEnabled) return;
    await _runCommand(
      (deviceId) => _playback?.isPlaying == true
          ? widget.service.pause(deviceId: deviceId)
          : widget.service.play(deviceId: deviceId),
    );
  }

  Future<void> _universalPrevious() async {
    if (!_controlsEnabled) return;
    await _runCommand(
      (deviceId) => widget.service.skipToPrevious(deviceId: deviceId),
    );
  }

  Future<void> _universalNext() async {
    if (!_controlsEnabled) return;
    await _runCommand(
      (deviceId) => widget.service.skipToNext(deviceId: deviceId),
    );
  }

  Future<void> _universalSeek(int positionMs) async {
    if (!_controlsEnabled) return;
    await _seek(positionMs);
  }

  void _publishPlayerState() {
    widget.playerBridge?.publish(
      SpotifyUniversalPlayback(
        isConnected: _account != null,
        isPremium: _account?.isPremium == true,
        playback: _playback,
        device: _targetDevice,
        isBusy: _isRunningCommand || _isDisconnecting,
        error: _visibleError,
        volumePercentOverride: _volumeDraft,
      ),
    );
  }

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
      _searchDebounceTimer?.cancel();
      _searchDebounceTimer = null;
      _searchGeneration++;
      _queuedSearch = null;
      if (_isSearching) {
        setState(() => _isSearching = false);
      }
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
    if (!_isPageActive) {
      return;
    }
    if (_selectedSection == _SpotifySection.queue && !_isRefreshingQueue) {
      await _refreshQueue();
    } else if (_selectedSection == _SpotifySection.recentlyPlayed ||
        _selectedSection == _SpotifySection.nowPlaying) {
      if (_needsRecentlyPlayedRefresh) {
        await _refreshRecentlyPlayed();
      }
    }
    _publishPlayerState();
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
        _publishPlayerState();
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
        _publishPlayerState();
      }
    }
  }

  Future<void> _disconnect() async {
    _pollTimer?.cancel();
    _pollTimer = null;
    _searchDebounceTimer?.cancel();
    _searchGeneration++;
    _queueGeneration++;
    _recentlyPlayedGeneration++;
    _queuedSearch = null;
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
          _volumeDraft = null;
          _connectionError = null;
          _devicesError = null;
          _playbackError = null;
          _controlError = null;
          _selectedSection = _SpotifySection.nowPlaying;
          _searchResults = const SpotifySearchResults.empty();
          _searchError = null;
          _isSearching = false;
          _queue = const SpotifyQueue.empty();
          _queueError = null;
          _queueLoaded = false;
          _recentlyPlayed = const [];
          _recentlyPlayedError = null;
          _recentlyPlayedLoaded = false;
          _recentlyPlayedFetchedAt = null;
        });
      }
    } on SpotifyServiceException catch (error) {
      _showError(error, source: 'connection');
    } finally {
      if (mounted) {
        setState(() => _isDisconnecting = false);
        _publishPlayerState();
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
      if (_selectedSection == _SpotifySection.nowPlaying) {
        await _refreshRecentlyPlayedIfNeeded();
      }
      return;
    }
    await Future.wait([_refreshDevices(), _refreshPlayback()]);
    if (_selectedSection == _SpotifySection.nowPlaying) {
      await _refreshRecentlyPlayedIfNeeded();
    }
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
        _publishPlayerState();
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
      final previousTrackKey = _trackKey(_playback?.track);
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
        _playbackError = null;
      });
      _updateProgressTicker();
      _nextPollDelay = _pollInterval;
      if (_selectedSection == _SpotifySection.queue &&
          previousTrackKey != _trackKey(playback?.track)) {
        unawaited(_refreshQueue());
      }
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
        _publishPlayerState();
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
    if (_playback?.isPlaying == true && _isPageActive) {
      _progressTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) {
          setState(() {});
          _publishPlayerState();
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
    } else if (error is SpotifyApiException && error.statusCode == 401) {
      message =
          'Spotify authorization expired. Disconnect and reconnect your '
          'Spotify account.';
    } else if (error is SpotifyApiException && error.statusCode == 403) {
      final details = error.message.toLowerCase();
      if (details.contains('scope') || details.contains('permission')) {
        message =
            'Spotify permission is missing. Disconnect and reconnect Spotify '
            'to grant the updated permissions.';
      } else if (_account?.isPremium != true) {
        message = 'Spotify Premium is required for playback control.';
      } else if (details.contains('restriction violated')) {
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
    final playbackDevice = _playback?.device;
    if (playbackDevice?.id == _selectedDeviceId) {
      return playbackDevice;
    }
    for (final device in _devices) {
      if (device.id == _selectedDeviceId) {
        return device;
      }
    }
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

  SpotifyDevice? get _activeDevice =>
      _devices.where((device) => device.isActive).firstOrNull ??
      _playback?.device;

  bool get _needsRecentlyPlayedRefresh =>
      !_recentlyPlayedLoaded ||
      _recentlyPlayedFetchedAt == null ||
      DateTime.now().difference(_recentlyPlayedFetchedAt!) >=
          const Duration(minutes: 1);

  Future<void> _refreshRecentlyPlayedIfNeeded() async {
    if (_needsRecentlyPlayedRefresh && !_isRefreshingRecentlyPlayed) {
      await _refreshRecentlyPlayed();
    }
  }

  String? _trackKey(SpotifyTrack? track) {
    if (track == null) {
      return null;
    }
    return track.uri ??
        track.id ??
        '${track.name}\u0000${track.artists.join(',')}';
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
    _publishPlayerState();
    try {
      await widget.service.transferPlayback(
        id,
        play: _playback?.isPlaying ?? false,
      );
      if (!mounted) {
        return;
      }
      widget.playerBridge?.activateSource();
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
        _publishPlayerState();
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
    _publishPlayerState();
    try {
      await command(_targetDevice?.id);
      if (!mounted) {
        return;
      }
      widget.playerBridge?.activateSource();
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
        _publishPlayerState();
        _schedulePoll();
      }
    }
  }

  Future<void> _seek(int positionMs) async {
    await _runCommand(
      (deviceId) => widget.service.seekTo(positionMs, deviceId: deviceId),
    );
  }

  void _queueVolume(int volume) {
    widget.playerBridge?.activateSource();
    setState(() {
      _volumeDraft = volume;
      _pendingVolume = volume;
    });
    _publishPlayerState();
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
      if (mounted) {
        _publishPlayerState();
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
      if (mounted) {
        _publishPlayerState();
      }
      if (mounted && _pendingVolume != null && _volumeDebounceTimer == null) {
        unawaited(_sendPendingVolume());
      }
    }
  }

  void _selectSection(_SpotifySection section) {
    if (_selectedSection == section) {
      return;
    }
    if (section != _SpotifySection.search) {
      _searchDebounceTimer?.cancel();
      _searchDebounceTimer = null;
      _searchGeneration++;
      _queuedSearch = null;
      _isSearching = false;
    }
    setState(() => _selectedSection = section);
    if (section == _SpotifySection.nowPlaying) {
      _updateProgressTicker();
      if (_isPageActive && _account?.isPremium == true) {
        unawaited(_refreshPlayback());
        unawaited(_refreshDevices());
        _schedulePoll();
      }
      if (_isPageActive) {
        unawaited(_refreshRecentlyPlayedIfNeeded());
      }
    } else if (section == _SpotifySection.queue) {
      _pollTimer?.cancel();
      _pollTimer = null;
      _progressTimer?.cancel();
      _progressTimer = null;
      unawaited(_refreshQueue());
      if (_isPageActive && _account?.isPremium == true) {
        unawaited(_refreshPlayback());
        unawaited(_refreshDevices());
        _schedulePoll();
      }
    } else {
      _pollTimer?.cancel();
      _pollTimer = null;
      _progressTimer?.cancel();
      _progressTimer = null;
      if (section == _SpotifySection.recentlyPlayed) {
        unawaited(_refreshRecentlyPlayedIfNeeded());
      }
    }
  }

  void _onSearchChanged(String query) {
    _searchDebounceTimer?.cancel();
    _searchDebounceTimer = null;
    final generation = ++_searchGeneration;
    _queuedSearch = null;
    final normalizedQuery = query.trim();
    setState(() {
      _searchResults = const SpotifySearchResults.empty();
      _searchError = null;
      _isSearching = normalizedQuery.isNotEmpty;
    });
    if (normalizedQuery.isEmpty) {
      return;
    }
    _searchDebounceTimer = Timer(const Duration(milliseconds: 400), () {
      _searchDebounceTimer = null;
      _queueSearch(normalizedQuery, generation);
    });
  }

  void _queueSearch(String query, int generation) {
    if (!_isPageActive ||
        _selectedSection != _SpotifySection.search ||
        generation != _searchGeneration) {
      return;
    }
    if (_isSearchInFlight) {
      _queuedSearch = (query, generation);
      return;
    }
    if (mounted) {
      setState(() => _isSearching = true);
    }
    unawaited(_performSearch(query, generation));
  }

  Future<void> _performSearch(String query, int generation) async {
    _isSearchInFlight = true;
    try {
      final results = await widget.service.search(query);
      if (!mounted ||
          !_isPageActive ||
          _selectedSection != _SpotifySection.search ||
          generation != _searchGeneration) {
        return;
      }
      setState(() {
        _searchResults = results;
        _searchError = null;
        _isSearching = false;
      });
    } on SpotifyServiceException catch (error) {
      if (mounted &&
          _isPageActive &&
          _selectedSection == _SpotifySection.search &&
          generation == _searchGeneration) {
        setState(() {
          _searchError = _featureErrorMessage(error, feature: 'search');
          _isSearching = false;
        });
      }
    } finally {
      _isSearchInFlight = false;
      final queuedSearch = _queuedSearch;
      _queuedSearch = null;
      if (queuedSearch != null) {
        _queueSearch(queuedSearch.$1, queuedSearch.$2);
      } else if (mounted &&
          _isPageActive &&
          _selectedSection == _SpotifySection.search &&
          generation == _searchGeneration) {
        setState(() => _isSearching = false);
      }
    }
  }

  Future<void> _refreshQueue() async {
    if (!_isPageActive || _account == null) {
      return;
    }
    if (_isRefreshingQueue) {
      _queueRefreshQueued = true;
      return;
    }
    _queueRefreshQueued = false;
    _isRefreshingQueue = true;
    final generation = _queueGeneration;
    setState(() => _queueError = null);
    try {
      final queue = await widget.service.getQueue();
      if (!mounted || !_isPageActive || generation != _queueGeneration) {
        return;
      }
      setState(() {
        _queue = queue;
        _queueLoaded = true;
        _queueError = null;
      });
    } on SpotifyServiceException catch (error) {
      if (mounted && _isPageActive && generation == _queueGeneration) {
        setState(() {
          _queueError = _featureErrorMessage(error, feature: 'queue');
          _queueLoaded = true;
        });
      }
    } finally {
      _isRefreshingQueue = false;
      if (mounted) {
        setState(() {});
      }
      if (_queueRefreshQueued &&
          _isPageActive &&
          _selectedSection == _SpotifySection.queue) {
        _queueRefreshQueued = false;
        unawaited(_refreshQueue());
      }
    }
  }

  Future<void> _refreshRecentlyPlayed() async {
    if (!_isPageActive || _account == null) {
      return;
    }
    if (_isRefreshingRecentlyPlayed) {
      return;
    }
    _isRefreshingRecentlyPlayed = true;
    final generation = _recentlyPlayedGeneration;
    setState(() => _recentlyPlayedError = null);
    try {
      final recentlyPlayed = await widget.service.getRecentlyPlayed();
      if (!mounted ||
          !_isPageActive ||
          generation != _recentlyPlayedGeneration) {
        return;
      }
      setState(() {
        _recentlyPlayed = recentlyPlayed;
        _recentlyPlayedLoaded = true;
        _recentlyPlayedFetchedAt = DateTime.now();
        _recentlyPlayedError = null;
      });
    } on SpotifyServiceException catch (error) {
      if (mounted && _isPageActive && generation == _recentlyPlayedGeneration) {
        setState(() {
          _recentlyPlayedError = _featureErrorMessage(
            error,
            feature: 'Recently Played',
          );
          _recentlyPlayedLoaded = true;
        });
      }
    } finally {
      _isRefreshingRecentlyPlayed = false;
      if (mounted) {
        setState(() {});
      }
    }
  }

  String _featureErrorMessage(
    SpotifyServiceException error, {
    required String feature,
  }) {
    if (error is! SpotifyApiException) {
      return error.message;
    }
    final details = error.message.toLowerCase();
    if (error.statusCode == 401) {
      return 'Spotify authorization expired. Disconnect and reconnect your '
          'Spotify account.';
    }
    if (error.statusCode == 403) {
      if (details.contains('scope') || details.contains('permission')) {
        return 'Spotify permission is missing for $feature. Disconnect and '
            'reconnect Spotify to grant the updated permissions.';
      }
      if (_account?.isPremium != true) {
        return 'Spotify Premium is required for this playback feature.';
      }
      return 'Spotify denied this $feature request. Check the account '
          'permissions and active playback device.';
    }
    if (error.statusCode == 404 && feature == 'playback') {
      return 'No active Spotify playback device is available.';
    }
    if (error.statusCode == 429) {
      final retryAfter = error.retryAfterSeconds;
      return retryAfter == null
          ? 'Spotify is rate limiting requests. Please try again shortly.'
          : 'Spotify is rate limiting requests. Try again in $retryAfter '
                'seconds.';
    }
    return error.message;
  }

  Future<void> _playSpotifyTrack(SpotifyTrack track) async {
    if (_isRunningCommand || _isDisconnecting) {
      return;
    }
    final uri = track.uri;
    if (uri == null || !uri.startsWith('spotify:track:')) {
      setState(
        () => _controlError = 'This Spotify item cannot be played as a track.',
      );
      return;
    }
    final deviceId = _targetDevice?.id;
    if (!_controlsEnabled || deviceId == null) {
      setState(() {
        _controlError = _account?.isPremium != true
            ? 'Spotify Premium is required to start playback.'
            : _targetDevice?.isRestricted == true
            ? 'This Spotify device does not allow remote playback.'
            : 'No available Spotify Connect device was found.';
      });
      return;
    }

    _playbackStateGeneration++;
    setState(() {
      _isRunningCommand = true;
      _controlError = null;
    });
    try {
      await widget.service.playTrack(uri, deviceId: deviceId);
      if (!mounted) {
        return;
      }
      widget.playerBridge?.activateSource();
      _clearError('control');
      await _refreshPlayback();
      if (_selectedSection == _SpotifySection.queue) {
        await _refreshQueue();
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

  String _formatPlayedAt(DateTime? playedAt) {
    if (playedAt == null) {
      return 'Playback time unavailable';
    }
    final local = playedAt.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '${local.month}/${local.day}  $hour:$minute';
  }

  Widget _glassCard({
    required Widget child,
    EdgeInsets padding = const EdgeInsets.all(18),
  }) {
    return AuroraSurface(
      radius: EucaRadii.large,
      padding: padding,
      child: SizedBox(width: double.infinity, child: child),
    );
  }

  Widget _buildConnectionHeader() {
    final account = _account;
    final activeDevice = _activeDevice;
    final status = _isLoadingSession
        ? 'Checking Spotify connection...'
        : account == null
        ? 'Spotify is not connected'
        : 'Connected to Spotify';
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 540;
        final connectEnabled =
            widget.service.isConfigured && !_isLoadingSession && !_isConnecting;
        final connectIcon = _isConnecting
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.black,
                ),
              )
            : const Icon(Icons.login_rounded, size: 18);
        return _glassCard(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 12 : 18,
            vertical: compact ? 10 : 14,
          ),
          child: Row(
            children: [
              Container(
                width: compact ? 38 : 44,
                height: compact ? 38 : 44,
                decoration: BoxDecoration(
                  color: _spotifyLime.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: _spotifyLime.withValues(alpha: 0.24),
                  ),
                ),
                child: Icon(
                  Icons.headphones_rounded,
                  color: _spotifyLime,
                  size: compact ? 22 : 25,
                ),
              ),
              SizedBox(width: compact ? 9 : 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Spotify Hub',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 16 : 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: account == null
                                ? Colors.white38
                                : _spotifyLime,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            status,
                            key: const ValueKey('spotify-connection-status'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: compact ? 10 : 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (account != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        '${account.displayName}  ·  '
                        '${activeDevice?.name ?? 'No active device'}',
                        key: const ValueKey('spotify-header-account-device'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (account == null)
                compact
                    ? IconButton(
                        key: const ValueKey('spotify-connect'),
                        tooltip: 'Connect Spotify',
                        onPressed: connectEnabled ? _connect : null,
                        icon: connectIcon,
                      )
                    : FilledButton.icon(
                        key: const ValueKey('spotify-connect'),
                        onPressed: connectEnabled ? _connect : null,
                        icon: connectIcon,
                        label: const Text('Connect Spotify'),
                        style: FilledButton.styleFrom(
                          backgroundColor: _spotifyLime,
                          foregroundColor: Colors.black,
                        ),
                      )
              else
                compact
                    ? IconButton(
                        key: const ValueKey('spotify-disconnect'),
                        tooltip: 'Disconnect Spotify',
                        onPressed: _isDisconnecting ? null : _disconnect,
                        icon: const Icon(Icons.logout_rounded, size: 18),
                      )
                    : OutlinedButton.icon(
                        key: const ValueKey('spotify-disconnect'),
                        onPressed: _isDisconnecting ? null : _disconnect,
                        icon: const Icon(Icons.logout_rounded, size: 18),
                        label: const Text('Disconnect'),
                      ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildNowPlaying() {
    final playback = _playback;
    final track = playback?.track;
    final deviceName = _activeDevice?.name;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 560;
        final artworkSize = compact ? 116.0 : 164.0;
        final artwork = _buildArtwork(
          track?.artworkUrl,
          artworkSize,
          key: const ValueKey('spotify-now-playing-artwork'),
        );
        final details = _buildTrackDetails(
          playback: playback,
          track: track,
          deviceName: deviceName,
          centered: compact,
        );
        return _glassCard(
          padding: EdgeInsets.all(compact ? 14 : 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'NOW PLAYING',
                          key: const ValueKey('spotify-now-playing-status'),
                          style: TextStyle(
                            color: _spotifyLime,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.15,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          track == null
                              ? 'Your Spotify session'
                              : playback?.isPlaying == true
                              ? 'Playing on ${deviceName ?? 'Spotify Connect'}'
                              : 'Paused · ${deviceName ?? 'Spotify Connect'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white60,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (track != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: playback?.isPlaying == true
                            ? _spotifyLime.withValues(alpha: 0.12)
                            : Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: playback?.isPlaying == true
                              ? _spotifyLime.withValues(alpha: 0.3)
                              : Colors.white.withValues(alpha: 0.1),
                        ),
                      ),
                      child: Text(
                        playback?.isPlaying == true ? 'PLAYING' : 'PAUSED',
                        style: TextStyle(
                          color: playback?.isPlaying == true
                              ? _spotifyLime
                              : Colors.white60,
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  IconButton(
                    key: const ValueKey('spotify-playback-refresh'),
                    tooltip: 'Refresh playback',
                    onPressed: _isRefreshingPlayback ? null : _loadDashboard,
                    icon: _isRefreshingPlayback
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
              SizedBox(height: compact ? 14 : 20),
              if (compact)
                Column(children: [artwork, const SizedBox(height: 14), details])
              else
                Row(
                  children: [
                    artwork,
                    const SizedBox(width: 20),
                    Expanded(child: details),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildArtwork(String? artworkUrl, double size, {Key? key}) {
    final placeholder = Container(
      width: size,
      height: size,
      color: Colors.white.withValues(alpha: 0.05),
      child: Icon(Icons.album_rounded, color: Colors.white38, size: size * 0.4),
    );
    return ClipRRect(
      key: key,
      borderRadius: BorderRadius.circular(14),
      child: artworkUrl == null || artworkUrl.isEmpty
          ? placeholder
          : Image.network(
              artworkUrl,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => placeholder,
            ),
    );
  }

  Widget _buildTrackDetails({
    required SpotifyPlaybackState? playback,
    required SpotifyTrack? track,
    required String? deviceName,
    required bool centered,
  }) {
    final alignment = centered
        ? CrossAxisAlignment.center
        : CrossAxisAlignment.start;
    if (track == null) {
      return Column(
        crossAxisAlignment: alignment,
        children: [
          Text(
            _isRefreshingPlayback
                ? 'Loading playback...'
                : 'Nothing is playing',
            key: const ValueKey('spotify-nothing-playing'),
            textAlign: centered ? TextAlign.center : TextAlign.start,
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
            key: const ValueKey('spotify-playing-device'),
            textAlign: centered ? TextAlign.center : TextAlign.start,
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: alignment,
      children: [
        Text(
          track.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: centered ? TextAlign.center : TextAlign.start,
          style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          track.artists.isEmpty ? 'Unknown artist' : track.artists.join(', '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: centered ? TextAlign.center : TextAlign.start,
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        ),
        const SizedBox(height: 4),
        Text(
          track.albumName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: centered ? TextAlign.center : TextAlign.start,
          style: const TextStyle(color: Colors.white54, fontSize: 11),
        ),
        const SizedBox(height: 7),
        Text(
          deviceName == null
              ? 'Spotify Connect device unavailable'
              : 'Playing on $deviceName',
          key: const ValueKey('spotify-playing-device'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: centered ? TextAlign.center : TextAlign.start,
          style: const TextStyle(color: Colors.white54, fontSize: 10),
        ),
        const SizedBox(height: 7),
        Text(
          playback?.isPlaying == true ? 'Playing' : 'Paused',
          style: const TextStyle(
            color: _spotifyLime,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _buildSectionSelector() {
    const sections = _SpotifySection.values;
    return SizedBox(
      height: 48,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final section in sections)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  key: ValueKey('spotify-section-${section.name}'),
                  label: Text(_sectionLabel(section)),
                  selected: _selectedSection == section,
                  onSelected: (_) => _selectSection(section),
                  selectedColor: _spotifyLime.withValues(alpha: 0.18),
                  backgroundColor: EucaColors.surface,
                  side: BorderSide(
                    color: _selectedSection == section
                        ? _spotifyLime.withValues(alpha: 0.55)
                        : Colors.white.withValues(alpha: 0.1),
                  ),
                  labelStyle: TextStyle(
                    color: _selectedSection == section
                        ? _spotifyLime
                        : Colors.white70,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _sectionLabel(_SpotifySection section) {
    return switch (section) {
      _SpotifySection.nowPlaying => 'Now Playing',
      _SpotifySection.search => 'Search',
      _SpotifySection.queue => 'Queue',
      _SpotifySection.recentlyPlayed => 'Recently Played',
    };
  }

  Widget _buildSelectedSection() {
    return switch (_selectedSection) {
      _SpotifySection.nowPlaying => Column(
        children: [
          _buildNowPlaying(),
          const SizedBox(height: 12),
          _buildQuickAccess(),
          const SizedBox(height: 12),
          _buildHubRecentlyPlayed(),
          const SizedBox(height: 12),
          _buildDevices(),
        ],
      ),
      _SpotifySection.search => _buildSearchSection(),
      _SpotifySection.queue => _buildQueueSection(),
      _SpotifySection.recentlyPlayed => _buildRecentlyPlayedSection(),
    };
  }

  Widget _buildQuickAccess() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.only(left: 2, bottom: 8),
          child: Text(
            'Quick Access',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: _buildQuickAccessCard(
                key: const ValueKey('spotify-quick-search'),
                icon: Icons.search_rounded,
                title: 'Search',
                detail: 'Find tracks, artists, albums',
                accent: EucaColors.cyan,
                onTap: () => _selectSection(_SpotifySection.search),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildQuickAccessCard(
                key: const ValueKey('spotify-quick-queue'),
                icon: Icons.queue_music_rounded,
                title: 'Queue',
                detail: 'See what plays next',
                accent: EucaColors.violet,
                onTap: () => _selectSection(_SpotifySection.queue),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildQuickAccessCard({
    required Key key,
    required IconData icon,
    required String title,
    required String detail,
    required Color accent,
    required VoidCallback onTap,
  }) {
    return AuroraSurface(
      key: key,
      radius: EucaRadii.medium,
      padding: EdgeInsets.zero,
      color: EucaColors.surface,
      child: InkWell(
        borderRadius: BorderRadius.circular(EucaRadii.medium),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, color: accent, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 9,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, color: accent, size: 18),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHubRecentlyPlayed() {
    final recentTracks = _recentlyPlayed.take(4).toList(growable: false);
    return _glassCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Recently Played',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
              TextButton(
                key: const ValueKey('spotify-hub-recent-view-all'),
                onPressed: () => _selectSection(_SpotifySection.recentlyPlayed),
                child: const Text('View all'),
              ),
              IconButton(
                key: const ValueKey('spotify-hub-recent-refresh'),
                tooltip: 'Refresh recently played',
                onPressed: _isRefreshingRecentlyPlayed
                    ? null
                    : () => unawaited(_refreshRecentlyPlayed()),
                icon: _isRefreshingRecentlyPlayed
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: _spotifyLime,
                        ),
                      )
                    : const Icon(Icons.refresh_rounded, size: 18),
              ),
            ],
          ),
          if (_recentlyPlayedError != null && recentTracks.isEmpty)
            _buildFeatureMessage(
              _recentlyPlayedError!,
              key: const ValueKey('spotify-hub-recent-error'),
              isError: true,
              onRetry: () => unawaited(_refreshRecentlyPlayed()),
            )
          else if (_isRefreshingRecentlyPlayed && !_recentlyPlayedLoaded)
            _buildFeatureMessage(
              'Loading recently played tracks...',
              key: const ValueKey('spotify-hub-recent-loading'),
              isLoading: true,
            )
          else if (recentTracks.isEmpty)
            _buildFeatureMessage(
              _recentlyPlayedError ?? 'No Spotify listening history yet.',
              key: const ValueKey('spotify-hub-recent-empty'),
              isError: _recentlyPlayedError != null,
              onRetry: _recentlyPlayedError == null
                  ? null
                  : () => unawaited(_refreshRecentlyPlayed()),
            )
          else ...[
            if (_recentlyPlayedError != null)
              _buildFeatureMessage(
                _recentlyPlayedError!,
                key: const ValueKey('spotify-hub-recent-stale-error'),
                isError: true,
              ),
            for (var index = 0; index < recentTracks.length; index++)
              _buildSpotifyTrackTile(
                recentTracks[index].track,
                key: ValueKey(
                  'spotify-hub-recent-track-'
                  '${recentTracks[index].track.uri ?? index}',
                ),
                detail: _formatPlayedAt(recentTracks[index].playedAt),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildSearchSection() {
    final query = _searchController.text.trim();
    final hasResults =
        _searchResults.tracks.isNotEmpty ||
        _searchResults.artists.isNotEmpty ||
        _searchResults.albums.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _glassCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: TextField(
            key: const ValueKey('spotify-search-field'),
            controller: _searchController,
            textInputAction: TextInputAction.search,
            onChanged: _onSearchChanged,
            onSubmitted: (value) {
              _searchDebounceTimer?.cancel();
              _searchDebounceTimer = null;
              _queueSearch(value.trim(), _searchGeneration);
            },
            decoration: InputDecoration(
              border: InputBorder.none,
              hintText: 'Search Spotify tracks, artists, and albums',
              hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear Spotify search',
                      onPressed: () {
                        _searchController.clear();
                        _onSearchChanged('');
                      },
                      icon: const Icon(Icons.close_rounded),
                    ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (_isSearching)
          _buildFeatureMessage(
            'Searching Spotify...',
            isLoading: true,
            key: const ValueKey('spotify-search-loading'),
          )
        else if (_searchError != null)
          _buildFeatureMessage(
            _searchError!,
            isError: true,
            key: const ValueKey('spotify-search-error'),
            onRetry: () => _queueSearch(query, _searchGeneration),
          )
        else if (query.isNotEmpty && !hasResults)
          _buildFeatureMessage(
            'No Spotify results found.',
            key: const ValueKey('spotify-search-empty'),
          )
        else if (query.isEmpty)
          _buildFeatureMessage(
            'Find tracks, artists, and albums in the Spotify catalog.',
            key: const ValueKey('spotify-search-prompt'),
          )
        else ...[
          if (_searchResults.tracks.isNotEmpty) ...[
            _buildResultHeading('Tracks'),
            for (var index = 0; index < _searchResults.tracks.length; index++)
              _buildSpotifyTrackTile(
                _searchResults.tracks[index],
                key: ValueKey(
                  'spotify-search-track-${_searchResults.tracks[index].uri ?? index}',
                ),
              ),
          ],
          if (_searchResults.artists.isNotEmpty) ...[
            _buildResultHeading('Artists'),
            for (var index = 0; index < _searchResults.artists.length; index++)
              _buildCatalogTile(
                key: ValueKey(
                  'spotify-search-artist-${_searchResults.artists[index].uri ?? index}',
                ),
                name: _searchResults.artists[index].name,
                detail: 'Artist',
                imageUrl: _searchResults.artists[index].imageUrl,
              ),
          ],
          if (_searchResults.albums.isNotEmpty) ...[
            _buildResultHeading('Albums'),
            for (var index = 0; index < _searchResults.albums.length; index++)
              _buildCatalogTile(
                key: ValueKey(
                  'spotify-search-album-${_searchResults.albums[index].uri ?? index}',
                ),
                name: _searchResults.albums[index].name,
                detail: _searchResults.albums[index].artists.join(', '),
                imageUrl: _searchResults.albums[index].imageUrl,
              ),
          ],
        ],
      ],
    );
  }

  Widget _buildQueueSection() {
    final tracks = _queue.tracks;
    final currentTrack = _queue.currentlyPlaying;
    return _glassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Spotify Queue',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                key: const ValueKey('spotify-queue-refresh'),
                tooltip: 'Refresh queue',
                onPressed: _isRefreshingQueue
                    ? null
                    : () => unawaited(_refreshQueue()),
                icon: _isRefreshingQueue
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
          const Padding(
            padding: EdgeInsets.only(bottom: 6),
            child: Text(
              'Queue tracks start by URI on the active device; Spotify does '
              'not expose a queue-index playback action.',
              style: TextStyle(color: Colors.white38, fontSize: 10),
            ),
          ),
          if (_queueError != null)
            _buildFeatureMessage(
              _queueError!,
              isError: true,
              key: const ValueKey('spotify-queue-error'),
              onRetry: () => unawaited(_refreshQueue()),
            )
          else if (_isRefreshingQueue && !_queueLoaded)
            _buildFeatureMessage(
              'Loading Spotify queue...',
              isLoading: true,
              key: const ValueKey('spotify-queue-loading'),
            )
          else if (currentTrack == null && tracks.isEmpty)
            _buildFeatureMessage(
              'The Spotify queue is empty.',
              key: const ValueKey('spotify-queue-empty'),
            )
          else ...[
            if (currentTrack != null) ...[
              _buildResultHeading('Currently Playing'),
              _buildSpotifyTrackTile(
                currentTrack,
                key: const ValueKey('spotify-queue-current'),
                isCurrent: true,
              ),
            ],
            if (tracks.isNotEmpty) ...[
              _buildResultHeading('Up Next'),
              for (var index = 0; index < tracks.length; index++)
                _buildSpotifyTrackTile(
                  tracks[index],
                  key: ValueKey(
                    'spotify-queue-track-${tracks[index].uri ?? index}',
                  ),
                ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildRecentlyPlayedSection() {
    return _glassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Recently Played',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                key: const ValueKey('spotify-recent-refresh'),
                tooltip: 'Refresh recently played',
                onPressed: _isRefreshingRecentlyPlayed
                    ? null
                    : () => unawaited(_refreshRecentlyPlayed()),
                icon: _isRefreshingRecentlyPlayed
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
          if (_recentlyPlayedError != null)
            _buildFeatureMessage(
              _recentlyPlayedError!,
              isError: true,
              key: const ValueKey('spotify-recent-error'),
              onRetry: () => unawaited(_refreshRecentlyPlayed()),
            )
          else if (_isRefreshingRecentlyPlayed && !_recentlyPlayedLoaded)
            _buildFeatureMessage(
              'Loading recently played tracks...',
              isLoading: true,
              key: const ValueKey('spotify-recent-loading'),
            )
          else if (_recentlyPlayed.isEmpty)
            _buildFeatureMessage(
              'No recently played Spotify tracks.',
              key: const ValueKey('spotify-recent-empty'),
            )
          else
            for (var index = 0; index < _recentlyPlayed.length; index++)
              _buildSpotifyTrackTile(
                _recentlyPlayed[index].track,
                key: ValueKey(
                  'spotify-recent-track-${_recentlyPlayed[index].track.uri ?? index}',
                ),
                detail: _formatPlayedAt(_recentlyPlayed[index].playedAt),
              ),
        ],
      ),
    );
  }

  Widget _buildSpotifyTrackTile(
    SpotifyTrack track, {
    required Key key,
    bool isCurrent = false,
    String? detail,
  }) {
    final canPlay =
        !isCurrent &&
        track.uri?.startsWith('spotify:track:') == true &&
        _controlsEnabled;
    return Container(
      key: key,
      margin: const EdgeInsets.only(top: 7),
      decoration: BoxDecoration(
        color: isCurrent
            ? _spotifyLime.withValues(alpha: 0.1)
            : Colors.white.withValues(alpha: 0.035),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isCurrent
              ? _spotifyLime.withValues(alpha: 0.42)
              : Colors.white.withValues(alpha: 0.06),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: canPlay ? () => unawaited(_playSpotifyTrack(track)) : null,
        child: Padding(
          padding: const EdgeInsets.all(9),
          child: Row(
            children: [
              _buildArtwork(track.artworkUrl, 48),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isCurrent ? _spotifyLime : Colors.white,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${track.artists.isEmpty ? 'Unknown artist' : track.artists.join(', ')}'
                      ' · ${track.albumName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 10,
                      ),
                    ),
                    if (detail != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        detail,
                        style: const TextStyle(
                          color: Colors.white38,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (isCurrent)
                const Icon(
                  Icons.graphic_eq_rounded,
                  color: _spotifyLime,
                  size: 19,
                )
              else
                Icon(
                  Icons.play_circle_outline_rounded,
                  color: canPlay ? _spotifyLime : Colors.white24,
                  size: 20,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCatalogTile({
    required Key key,
    required String name,
    required String detail,
    required String? imageUrl,
  }) {
    return Container(
      key: key,
      margin: const EdgeInsets.only(top: 7),
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.035),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          _buildArtwork(imageUrl, 48),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  detail.isEmpty ? 'Spotify catalog' : detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white60, fontSize: 10),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResultHeading(String label) {
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 3),
      child: Text(
        label,
        style: const TextStyle(
          color: _spotifyLime,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _buildFeatureMessage(
    String message, {
    Key? key,
    bool isError = false,
    bool isLoading = false,
    VoidCallback? onRetry,
  }) {
    return Container(
      key: key,
      width: double.infinity,
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: isError
            ? const Color(0x33FF9EAA)
            : Colors.white.withValues(alpha: 0.035),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          if (isLoading) ...[
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: _spotifyLime,
              ),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: isError ? EucaColors.error : EucaColors.secondaryText,
                fontSize: 11,
              ),
            ),
          ),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }

  Widget _buildDevices() {
    final activeDevice = _activeDevice;
    return _glassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Spotify Connect devices',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      activeDevice == null
                          ? 'Choose a device to start Spotify playback'
                          : 'Active device · ${activeDevice.name}',
                      key: const ValueKey('spotify-active-device-summary'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: activeDevice == null
                            ? Colors.white54
                            : _spotifyLime,
                        fontSize: 10,
                      ),
                    ),
                  ],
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
    final isHighlighted = isSelected || device.isActive;
    final canTransfer =
        device.id != null && !device.isActive && !device.isRestricted;
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: isHighlighted
            ? _spotifyLime.withValues(alpha: 0.08)
            : Colors.white.withValues(alpha: 0.025),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isHighlighted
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
          if (device.isActive || isSelected)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (device.isActive)
                    _deviceBadge(
                      'ACTIVE',
                      const Color(0xFF65E6D2),
                      key: ValueKey('spotify-device-${device.id}-active'),
                    ),
                  if (isSelected)
                    Padding(
                      padding: EdgeInsets.only(top: device.isActive ? 3 : 0),
                      child: _deviceBadge(
                        'SELECTED',
                        const Color(0xFFB7A8FF),
                        key: ValueKey('spotify-device-${device.id}-selected'),
                      ),
                    ),
                ],
              ),
            ),
          if (device.isRestricted)
            const Padding(
              padding: EdgeInsets.only(right: 6),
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
            ),
        ],
      ),
    );
  }

  Widget _deviceBadge(String label, Color color, {required Key key}) {
    return Container(
      key: key,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 8,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
        ),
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
          if (_visibleError != null)
            Container(
              key: const ValueKey('spotify-connection-error'),
              width: double.infinity,
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0x33FF9EAA),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _visibleError!,
                style: const TextStyle(color: EucaColors.error, fontSize: 11),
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
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildSectionSelector(),
                    const SizedBox(height: 8),
                    _buildSelectedSection(),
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
