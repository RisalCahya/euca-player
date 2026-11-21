import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';

import '../services/spotify_service.dart';

const Color _spotifyLime = Color(0xFFB9F66A);

enum _SpotifySection { nowPlaying, search, queue, recentlyPlayed }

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
  bool _recentlyPlayedRefreshQueued = false;
  bool _recentlyPlayedLoaded = false;
  DateTime? _recentlyPlayedFetchedAt;
  int _recentlyPlayedGeneration = 0;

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
    _searchDebounceTimer?.cancel();
    _searchController.dispose();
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
    } else if (_selectedSection == _SpotifySection.recentlyPlayed &&
        (!_recentlyPlayedLoaded ||
            _recentlyPlayedFetchedAt == null ||
            DateTime.now().difference(_recentlyPlayedFetchedAt!) >=
                const Duration(minutes: 1))) {
      await _refreshRecentlyPlayed();
    }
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
          _seekDraft = null;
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
        _seekDraft = null;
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
      }
      if (_playbackRefreshQueued && _isPageActive) {
        _playbackRefreshQueued = false;
        unawaited(_refreshPlayback());
      }
    }
  }

  void _schedulePoll() {
    _pollTimer?.cancel();
    if (!_isPageActive ||
        _isDisconnecting ||
        _account?.isPremium != true ||
        (_selectedSection != _SpotifySection.nowPlaying &&
            _selectedSection != _SpotifySection.queue)) {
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
    if (_playback?.isPlaying == true &&
        _selectedSection == _SpotifySection.nowPlaying) {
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
      if (section == _SpotifySection.recentlyPlayed &&
          (!_recentlyPlayedLoaded ||
              _recentlyPlayedFetchedAt == null ||
              DateTime.now().difference(_recentlyPlayedFetchedAt!) >=
                  const Duration(minutes: 1))) {
        unawaited(_refreshRecentlyPlayed());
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
      _recentlyPlayedRefreshQueued = true;
      return;
    }
    _recentlyPlayedRefreshQueued = false;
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
      if (mounted &&
          _isPageActive &&
          generation == _recentlyPlayedGeneration) {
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
      if (_recentlyPlayedRefreshQueued &&
          _isPageActive &&
          _selectedSection == _SpotifySection.recentlyPlayed) {
        _recentlyPlayedRefreshQueued = false;
        unawaited(_refreshRecentlyPlayed());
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
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 500;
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
        return Row(
          children: [
            Icon(
              Icons.headphones_rounded,
              color: _spotifyLime,
              size: compact ? 24 : 28,
            ),
            SizedBox(width: compact ? 8 : 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Spotify Controller',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact ? 16 : 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    status,
                    key: const ValueKey('spotify-connection-status'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white60,
                      fontSize: compact ? 10 : 12,
                    ),
                  ),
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
        );
      },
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
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 600;
        final artworkSize = compact ? 152.0 : 196.0;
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Now Playing',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (!compact && deviceName != null)
                    Flexible(
                      child: Text(
                        'Playing on $deviceName',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 11,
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
              if (compact && deviceName != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    'Connected to $deviceName',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white60, fontSize: 11),
                  ),
                ),
              SizedBox(height: compact ? 12 : 18),
              if (compact)
                Column(children: [artwork, const SizedBox(height: 14), details])
              else
                Row(
                  children: [
                    artwork,
                    const SizedBox(width: 22),
                    Expanded(child: details),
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
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 10,
                        ),
                      ),
                      Text(
                        _formatTime(duration),
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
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
                  backgroundColor: const Color(0x331A3838),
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
          _buildControls(),
          const SizedBox(height: 12),
          _buildDevices(),
        ],
      ),
      _SpotifySection.search => _buildSearchSection(),
      _SpotifySection.queue => _buildQueueSection(),
      _SpotifySection.recentlyPlayed => _buildRecentlyPlayedSection(),
    };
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
            ? const Color(0x33FFB4AB)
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
                color: isError ? const Color(0xFFFFB4AB) : Colors.white60,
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
