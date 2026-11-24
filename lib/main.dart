import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import 'design_system.dart';
import 'models/track.dart';
import 'models/music_playlist.dart';
import 'services/audio_playback_service.dart';
import 'services/dynamic_window_manager.dart';
import 'services/favorite_service.dart';
import 'services/local_music_service.dart';
import 'services/playlist_service.dart';
import 'services/recently_played_service.dart';
import 'services/settings_service.dart';
import 'services/spotify_service.dart';
import 'widgets/albums_view.dart';
import 'widgets/dynamic_mode_view.dart';
import 'widgets/music_library_view.dart';
import 'widgets/playlist_name_dialog.dart';
import 'widgets/playlist_view.dart';
import 'widgets/settings_view.dart';
import 'widgets/spotify_controller_view.dart';
import 'widgets/spotify_player_bridge.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final windowManager = MethodChannelDynamicWindowManager();
  final initialDynamicMode = windowManager.isSupported
      ? await windowManager.getIsDynamic()
      : false;
  runApp(EucaPlayerApp(initialDynamicMode: initialDynamicMode));
}

const Color lime = EucaColors.cyan;
const Color glass = EucaColors.surfaceStrong;

enum _PlaybackSource { none, local, spotify }

class EucaPlayerApp extends StatelessWidget {
  const EucaPlayerApp({this.initialDynamicMode = false, super.key});

  final bool initialDynamicMode;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'EUCA Player',
      theme: eucaTheme(),
      home: EucaHome(initialDynamicMode: initialDynamicMode),
    );
  }
}

class EucaHome extends StatefulWidget {
  const EucaHome({
    super.key,
    this.playlistService,
    this.favoriteService,
    this.recentlyPlayedService,
    this.settingsService,
    this.localMusicService,
    this.spotifyService,
    this.dynamicWindowManager,
    this.initialDynamicMode = false,
  });

  final PlaylistService? playlistService;
  final FavoriteService? favoriteService;
  final RecentlyPlayedService? recentlyPlayedService;
  final SettingsService? settingsService;
  final LocalMusicService? localMusicService;
  final SpotifyService? spotifyService;
  final DynamicWindowManager? dynamicWindowManager;
  final bool initialDynamicMode;

  @override
  State<EucaHome> createState() => _EucaHomeState();
}

class _EucaHomeState extends State<EucaHome> {
  int selectedMenu = _homeMenu;
  bool _hasOpenedSpotify = false;
  late bool _isDynamicMode = widget.initialDynamicMode;
  bool _isDynamicWindowErrorReported = false;
  bool _isChangingDynamicMode = false;
  bool _isRestoringNormalMode = false;
  _PlaybackSource _playbackSource = _PlaybackSource.none;
  final SpotifyPlayerBridge _spotifyPlayerBridge = SpotifyPlayerBridge();
  SpotifyUniversalPlayback _spotifyPlayback =
      const SpotifyUniversalPlayback.empty();
  Duration? _spotifySeekPosition;
  Timer? _spotifyPlayerProgressTimer;
  double volume = 0.7;
  double _lastNonMutedVolume = 0.7;
  int _lastSpotifyVolume = 50;
  late final LocalMusicService _localMusicService =
      widget.localMusicService ?? LocalMusicService();
  late final PlaylistService _playlistService =
      widget.playlistService ?? PlaylistService();
  late final FavoriteService _favoriteService =
      widget.favoriteService ?? FavoriteService();
  late final RecentlyPlayedService _recentlyPlayedService =
      widget.recentlyPlayedService ?? RecentlyPlayedService();
  late final SettingsService _settingsService =
      widget.settingsService ?? SettingsService();
  late final DynamicWindowManager _dynamicWindowManager =
      widget.dynamicWindowManager ?? MethodChannelDynamicWindowManager();
  SpotifyService? _spotifyService;
  final List<Track> _tracks = [];
  AppSettings _settings = AppSettings.defaults;
  Set<String> _favoriteTrackPaths = {};
  List<String> _recentTrackPaths = const [];
  List<MusicPlaylist> _playlists = const [];
  List<Track> _playbackQueue = const [];
  AudioPlaybackService? _audioPlayer;
  StreamSubscription<PlayerException>? _playbackErrorSubscription;
  StreamSubscription<int?>? _currentIndexSubscription;
  Track? _currentTrack;
  Duration? _seekPosition;
  String? _selectedFolder;
  String? _activePlaylistId;
  String? _libraryTargetPlaylistId;
  bool _isScanning = false;
  bool _isLoadingPlaylists = true;
  bool _isLoadingFavorites = true;
  bool _isLoadingRecentlyPlayed = true;
  bool _isLoadingSettings = true;
  bool _isSavingFavorites = false;
  bool _isStartingPlayback = false;
  int _metadataErrorCount = 0;
  int _failedFolderCount = 0;
  late final Future<void> _playlistsReady;
  late final Future<void> _favoritesReady;
  late final Future<void> _recentlyPlayedReady;
  late final Future<void> _settingsReady;

  static const _homeMenu = 0;
  static const _searchMenu = 1;
  static const _libraryMenu = 2;
  static const _playlistsMenu = 3;
  static const _settingsMenu = 4;
  static const _likedSongsMenu = 5;
  static const _recentlyPlayedMenu = 6;
  static const _albumsMenu = 7;
  static const _spotifyMenu = 8;

  final menus = [
    (Icons.home_rounded, 'Home'),
    (Icons.search_rounded, 'Search'),
    (Icons.library_music_rounded, 'Your Library'),
    (Icons.queue_music_rounded, 'Playlists'),
    (Icons.settings_rounded, 'Settings'),
  ];

  AudioPlaybackService get _player => _audioPlayer ??= AudioPlaybackService();

  bool get _isSpotifySource => _playbackSource == _PlaybackSource.spotify;

  double get _universalVolume => _isSpotifySource
      ? ((_spotifyPlayback.volumePercent ?? _lastSpotifyVolume) / 100)
            .clamp(0.0, 1.0)
            .toDouble()
      : volume;

  @override
  void initState() {
    super.initState();
    _spotifyPlayerBridge.addListener(_handleSpotifyPlaybackChanged);
    _spotifyPlayerBridge.onSourceActivated = _activateSpotifySource;
    _playlistsReady = _loadPlaylists();
    _favoritesReady = _loadFavorites();
    _recentlyPlayedReady = _loadRecentlyPlayed();
    _settingsReady = _loadSettings();
    unawaited(_playlistsReady);
    unawaited(_favoritesReady);
    unawaited(_recentlyPlayedReady);
    unawaited(_settingsReady);
  }

  Future<void> _setDynamicMode(bool enabled) async {
    if (!_dynamicWindowManager.isSupported ||
        _isChangingDynamicMode ||
        enabled == _isDynamicMode) {
      return;
    }
    _isChangingDynamicMode = true;
    _isRestoringNormalMode = !enabled;
    if (enabled) {
      _isDynamicWindowErrorReported = false;
      setState(() => _isDynamicMode = true);
    }
    try {
      await _dynamicWindowManager.setDynamic(enabled);
      if (mounted) {
        setState(() => _isDynamicMode = enabled);
      }
    } on PlatformException catch (error) {
      if (mounted) {
        setState(() => _isDynamicMode = !enabled);
      }
      _showMessage('Could not change display mode: ${error.message}');
    } finally {
      _isChangingDynamicMode = false;
      _isRestoringNormalMode = false;
    }
  }

  Future<void> _resizeDynamicWindow(double width, double height) async {
    if (!_isDynamicMode ||
        _isRestoringNormalMode ||
        _isDynamicWindowErrorReported) {
      return;
    }
    try {
      await _dynamicWindowManager.setSize(width, height);
    } on PlatformException catch (error) {
      _reportDynamicWindowError(error);
    }
  }

  Future<void> _startDynamicWindowDrag() async {
    if (!_isDynamicMode ||
        _isRestoringNormalMode ||
        _isDynamicWindowErrorReported) {
      return;
    }
    try {
      await _dynamicWindowManager.startDrag();
    } on PlatformException catch (error) {
      _reportDynamicWindowError(error);
    }
  }

  void _reportDynamicWindowError(PlatformException error) {
    if (_isDynamicWindowErrorReported) return;
    _isDynamicWindowErrorReported = true;
    _showMessage('Dynamic Mode window error: ${error.message}');
  }

  @override
  void dispose() {
    _spotifyPlayerBridge
      ..removeListener(_handleSpotifyPlaybackChanged)
      ..clearCommands()
      ..dispose();
    _spotifyPlayerProgressTimer?.cancel();
    unawaited(_playbackErrorSubscription?.cancel());
    unawaited(_currentIndexSubscription?.cancel());
    if (_audioPlayer != null) {
      unawaited(_audioPlayer!.dispose());
    }
    _spotifyService?.dispose();
    super.dispose();
  }

  void _handleSpotifyPlaybackChanged() {
    if (!mounted) return;
    final playback = _spotifyPlayerBridge.playback;
    setState(() {
      _spotifyPlayback = playback;
      if (playback.volumePercent != null && playback.volumePercent! > 0) {
        _lastSpotifyVolume = playback.volumePercent!;
      }
      final localIsPlaying = _audioPlayer?.isPlaying ?? false;
      final shouldActivateFromVisiblePage =
          selectedMenu == _spotifyMenu &&
          (playback.isPlaying || !localIsPlaying);
      final shouldActivateFromDynamicMode =
          _isDynamicMode && playback.isPlaying && !localIsPlaying;
      if (playback.isConnected &&
          playback.track != null &&
          (shouldActivateFromVisiblePage ||
              shouldActivateFromDynamicMode)) {
        _playbackSource = _PlaybackSource.spotify;
      }
      if (_isSpotifySource && !playback.isConnected) {
        _playbackSource = _currentTrack == null
            ? _PlaybackSource.none
            : _PlaybackSource.local;
      }
    });
    _syncSpotifyPlayerProgressTimer();
  }

  void _activateSpotifySource() {
    if (!mounted) return;
    setState(() => _playbackSource = _PlaybackSource.spotify);
    _syncSpotifyPlayerProgressTimer();
  }

  void _syncSpotifyPlayerProgressTimer() {
    if (!_isSpotifySource || !_spotifyPlayback.isPlaying) {
      _spotifyPlayerProgressTimer?.cancel();
      _spotifyPlayerProgressTimer = null;
      return;
    }
    _spotifyPlayerProgressTimer ??= Timer.periodic(const Duration(seconds: 1), (
      _,
    ) {
      if (!mounted) return;
      if (!_isSpotifySource || !_spotifyPlayback.isPlaying) {
        _spotifyPlayerProgressTimer?.cancel();
        _spotifyPlayerProgressTimer = null;
        return;
      }
      setState(() {});
    });
  }

  Future<void> _loadPlaylists() async {
    try {
      final playlists = await _playlistService.loadPlaylists();
      if (mounted) {
        setState(() => _playlists = playlists);
      }
    } on FileSystemException catch (error) {
      _showMessage('Could not load playlists: ${error.message}');
    } on FormatException catch (error) {
      _showMessage('Could not read saved playlists: ${error.message}');
    } finally {
      if (mounted) {
        setState(() => _isLoadingPlaylists = false);
      }
    }
  }

  Future<bool> _savePlaylists(List<MusicPlaylist> playlists) async {
    try {
      await _playlistService.savePlaylists(playlists);
      if (mounted) {
        setState(() => _playlists = List.unmodifiable(playlists));
      }
      return true;
    } on FileSystemException catch (error) {
      _showMessage('Could not save playlists: ${error.message}');
    } on FormatException catch (error) {
      _showMessage('Could not save playlists: ${error.message}');
    }
    return false;
  }

  Future<void> _loadSettings() async {
    AppSettings settings;
    try {
      settings = await _settingsService.loadSettings();
    } on FileSystemException catch (error) {
      settings = AppSettings.defaults;
      _showMessage('Could not load settings: ${error.message}');
    } on FormatException catch (error) {
      settings = AppSettings.defaults;
      _showMessage('Could not read saved settings: ${error.message}');
    }

    if (!mounted) {
      return;
    }
    setState(() {
      _settings = settings;
      _selectedFolder = settings.musicFolderPath;
      volume = settings.defaultVolume;
      _lastNonMutedVolume = settings.defaultVolume > 0
          ? settings.defaultVolume
          : AppSettings.defaults.defaultVolume;
      _isLoadingSettings = false;
    });

    final folder = settings.musicFolderPath;
    if (folder != null && folder.isNotEmpty) {
      await _scanMusicFolder(folder, persistSettings: false);
    }
  }

  Future<bool> _saveSettings(AppSettings settings) async {
    try {
      await _settingsService.saveSettings(settings);
      if (mounted) {
        setState(() => _settings = settings);
      }
      return true;
    } on FileSystemException catch (error) {
      _showMessage('Could not save settings: ${error.message}');
    } on FormatException catch (error) {
      _showMessage('Could not save settings: ${error.message}');
    }
    return false;
  }

  Future<void> _chooseMusicFolder() async {
    await _settingsReady;
    if (!mounted) {
      return;
    }
    if (_isScanning) {
      return;
    }

    try {
      final folder = await _localMusicService.chooseFolder(
        initialDirectory: _selectedFolder,
      );
      if (folder == null || !mounted) {
        return;
      }

      await _scanMusicFolder(folder);
    } on PlatformException catch (error) {
      _showMessage('Could not open the folder picker: ${error.message}');
    }
  }

  Future<void> _rescanMusicLibrary() async {
    await _settingsReady;
    final folder = _selectedFolder;
    if (folder == null || folder.isEmpty) {
      _showMessage('Choose a music folder before rescanning the library.');
      return;
    }
    await _scanMusicFolder(folder);
  }

  Future<void> _scanMusicFolder(
    String folder, {
    bool persistSettings = true,
  }) async {
    if (_isScanning || folder.isEmpty || !mounted) {
      return;
    }

    final updatedSettings = _settings.copyWith(musicFolderPath: folder);
    setState(() {
      _isScanning = true;
      _selectedFolder = folder;
      if (persistSettings) {
        _settings = updatedSettings;
      }
      _tracks.clear();
      _metadataErrorCount = 0;
      _failedFolderCount = 0;
    });

    if (persistSettings) {
      await _saveSettings(updatedSettings);
    }
    if (!mounted) {
      return;
    }

    try {
      final result = await _localMusicService.scanFolder(folder);
      if (!mounted) {
        return;
      }
      setState(() {
        _tracks.addAll(result.tracks);
        _metadataErrorCount = result.metadataErrorCount;
        _failedFolderCount = result.failedFolderCount;
      });

      final scanNotes = <String>[];
      if (result.tracks.isEmpty) {
        scanNotes.add('No supported audio files were found.');
      }
      if (result.metadataErrorCount > 0) {
        scanNotes.add(
          'Metadata could not be read for '
          '${result.metadataErrorCount} file(s).',
        );
      }
      if (result.failedFolderCount > 0) {
        scanNotes.add(
          '${result.failedFolderCount} subfolder(s) could not be scanned.',
        );
      }
      if (scanNotes.isNotEmpty) {
        _showMessage(
          'Found ${result.tracks.length} track(s). ${scanNotes.join(' ')}',
        );
      }
    } on MusicScanException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _tracks.addAll(error.partialResult.tracks);
        _metadataErrorCount = error.partialResult.metadataErrorCount;
        _failedFolderCount = error.partialResult.failedFolderCount;
      });
      _showMessage(
        'Library scan stopped: ${error.cause.message}. '
        'Kept ${error.partialResult.tracks.length} track(s) found before '
        'the error.',
      );
    } on FileSystemException catch (error) {
      _showMessage('Could not scan the selected folder: ${error.message}');
    } finally {
      if (mounted) {
        setState(() => _isScanning = false);
      }
    }
  }

  Future<void> _playTrack(Track track) => _playQueueTrack(_tracks, track);

  Future<void> _playQueueTrack(List<Track> queue, Track track) async {
    _listenForPlaybackErrors();
    final index = queue.indexOf(track);
    if (index < 0) {
      _showMessage('The selected track is no longer in the music list.');
      return;
    }

    _playbackQueue = List.unmodifiable(queue);
    _listenForCurrentTrackChanges();
    _isStartingPlayback = true;
    try {
      await _player.setVolume(volume);
      await _player.playQueue(_playbackQueue, index);
      if (mounted) {
        setState(() {
          _currentTrack = track;
          _playbackSource = _PlaybackSource.local;
        });
        _syncSpotifyPlayerProgressTimer();
      }
      await _recordRecentlyPlayed(track);
    } on PlayerException catch (error) {
      _showMessage('Could not play "${track.title}": ${error.message}');
    } on PlayerInterruptedException catch (error) {
      _showMessage('Playback was interrupted: ${error.message}');
    } finally {
      _isStartingPlayback = false;
    }
  }

  Future<void> _playPlaylist(MusicPlaylist playlist) async {
    if (playlist.tracks.isEmpty) {
      _showMessage('This playlist has no songs to play.');
      return;
    }
    await _playQueueTrack(playlist.tracks, playlist.tracks.first);
  }

  Future<void> _playTrackInPlaylist(MusicPlaylist playlist, Track track) =>
      _playQueueTrack(playlist.tracks, track);

  Future<void> _togglePlayback() async {
    if (_currentTrack == null) {
      return;
    }

    await _runPlaybackAction(_player.togglePlayback);
  }

  void _listenForPlaybackErrors() {
    _playbackErrorSubscription ??= _player.errorStream.listen((error) {
      if (mounted) {
        _showMessage('Playback failed: ${error.message}');
      }
    });
  }

  void _listenForCurrentTrackChanges() {
    _currentIndexSubscription ??= _player.currentIndexStream.listen((index) {
      final track = index != null && index < _playbackQueue.length
          ? _playbackQueue[index]
          : null;
      if (mounted && track != _currentTrack) {
        setState(() {
          _currentTrack = track;
          if (track != null) {
            _playbackSource = _PlaybackSource.local;
          } else if (_playbackSource == _PlaybackSource.local) {
            _playbackSource = _PlaybackSource.none;
          }
        });
        _syncSpotifyPlayerProgressTimer();
        if (!_isStartingPlayback && track != null && _player.isPlaying) {
          unawaited(_recordRecentlyPlayed(track));
        }
      }
    });
  }

  Future<void> _runPlaybackAction(Future<void> Function() action) async {
    _listenForPlaybackErrors();
    try {
      await action();
    } on PlayerException catch (error) {
      _showMessage('Playback failed: ${error.message}');
    } on PlayerInterruptedException catch (error) {
      _showMessage('Playback was interrupted: ${error.message}');
    }
  }

  Future<void> _seekTo(double seconds, Duration? duration) async {
    if (_currentTrack == null ||
        duration == null ||
        duration <= Duration.zero) {
      return;
    }
    final position = Duration(milliseconds: (seconds * 1000).round());
    final boundedPosition = position > duration ? duration : position;
    await _runPlaybackAction(() => _player.seek(boundedPosition));
  }

  Future<void> _setVolume(double value) async {
    final previousVolume = volume;
    final previousRestoreVolume = _lastNonMutedVolume;
    setState(() {
      volume = value;
      if (value > 0) {
        _lastNonMutedVolume = value;
      }
    });
    try {
      await _player.setVolume(value);
    } on PlayerException catch (error) {
      if (mounted) {
        setState(() {
          volume = previousVolume;
          _lastNonMutedVolume = previousRestoreVolume;
        });
      }
      _showMessage('Playback failed: ${error.message}');
    } on PlayerInterruptedException catch (error) {
      if (mounted) {
        setState(() {
          volume = previousVolume;
          _lastNonMutedVolume = previousRestoreVolume;
        });
      }
      _showMessage('Playback was interrupted: ${error.message}');
    }
  }

  Future<void> _toggleMute() async {
    if (volume > 0) {
      await _setVolume(0);
    } else {
      await _setVolume(_lastNonMutedVolume);
    }
  }

  void _setUniversalVolume(double value) {
    if (_isSpotifySource) {
      final percent = (value * 100).round().clamp(0, 100).toInt();
      if (percent > 0) {
        _lastSpotifyVolume = percent;
      }
      _spotifyPlayerBridge.onVolumeChanged?.call(percent);
      return;
    }
    unawaited(_setVolume(value));
  }

  void _toggleUniversalMute() {
    if (!_isSpotifySource) {
      unawaited(_toggleMute());
      return;
    }
    final currentVolume = _universalVolume;
    _setUniversalVolume(currentVolume > 0 ? 0 : _lastSpotifyVolume / 100);
  }

  String get _universalTrackTitle {
    if (_isSpotifySource) {
      return _spotifyPlayback.track?.name ?? 'Nothing playing';
    }
    return _currentTrack?.title ?? 'Nothing playing';
  }

  String get _universalTrackArtist {
    if (_isSpotifySource) {
      return _spotifyPlayback.track?.artists.join(', ') ??
          'Waiting for Spotify playback';
    }
    return _currentTrack?.artist ?? 'Choose your favorite music';
  }

  bool get _hasUniversalTrack =>
      _isSpotifySource ? _spotifyPlayback.track != null : _currentTrack != null;

  bool get _canChangeUniversalVolume =>
      !_isSpotifySource || _spotifyPlayback.canChangeVolume;

  String get _sourceLabel => switch (_playbackSource) {
    _PlaybackSource.local => 'LOCAL MUSIC',
    _PlaybackSource.spotify => 'SPOTIFY CONNECT',
    _PlaybackSource.none => 'NOTHING PLAYING',
  };

  Duration? get _universalDuration {
    if (_isSpotifySource) {
      final durationMs = _spotifyPlayback.track?.durationMs;
      return durationMs == null ? null : Duration(milliseconds: durationMs);
    }
    return _currentTrack?.duration;
  }

  Future<bool> _setDefaultVolume(double value) async {
    final updatedSettings = _settings.copyWith(defaultVolume: value);
    if (!await _saveSettings(updatedSettings) || !mounted) {
      return false;
    }

    setState(() {
      volume = value;
      if (value > 0) {
        _lastNonMutedVolume = value;
      }
    });
    if (_audioPlayer != null) {
      await _setVolume(value);
    }
    return true;
  }

  Future<void> _resetSettings() async {
    try {
      final defaults = await _settingsService.resetSettings();
      if (!mounted) {
        return;
      }
      setState(() {
        _settings = defaults;
        _selectedFolder = null;
        _tracks.clear();
        _metadataErrorCount = 0;
        _failedFolderCount = 0;
        volume = defaults.defaultVolume;
        _lastNonMutedVolume = defaults.defaultVolume;
      });
      if (_audioPlayer != null) {
        await _setVolume(defaults.defaultVolume);
      }
      _showMessage('Settings reset. Playlists and favorites were kept.');
    } on FileSystemException catch (error) {
      _showMessage('Could not reset settings: ${error.message}');
    }
  }

  Future<void> _loadFavorites() async {
    try {
      final paths = await _favoriteService.loadFavoritePaths();
      if (mounted) {
        setState(() => _favoriteTrackPaths = paths);
      }
    } on FileSystemException catch (error) {
      _showMessage('Could not load favorites: ${error.message}');
    } on FormatException catch (error) {
      _showMessage('Could not read saved favorites: ${error.message}');
    } finally {
      if (mounted) {
        setState(() => _isLoadingFavorites = false);
      }
    }
  }

  Future<void> _loadRecentlyPlayed() async {
    try {
      final paths = await _recentlyPlayedService.loadTrackPaths();
      if (mounted) {
        setState(() => _recentTrackPaths = paths);
      }
    } on FileSystemException catch (error) {
      _showMessage('Could not load recently played tracks: ${error.message}');
    } on FormatException catch (error) {
      _showMessage('Could not read recently played history: ${error.message}');
    } finally {
      if (mounted) {
        setState(() => _isLoadingRecentlyPlayed = false);
      }
    }
  }

  Future<void> _recordRecentlyPlayed(Track track) async {
    await _recentlyPlayedReady;
    if (!mounted ||
        (_recentTrackPaths.isNotEmpty &&
            _recentTrackPaths.first == track.path)) {
      return;
    }
    try {
      final paths = await _recentlyPlayedService.recordPlayedPath(track.path);
      if (mounted) {
        setState(() => _recentTrackPaths = paths);
      }
    } on FileSystemException catch (error) {
      _showMessage('Could not save recently played history: ${error.message}');
    } on FormatException catch (error) {
      _showMessage('Could not save recently played history: ${error.message}');
    }
  }

  Future<void> _toggleFavorite() async {
    await _favoritesReady;
    if (!mounted) {
      return;
    }
    final track = _currentTrack;
    if (track == null || _isSavingFavorites) {
      return;
    }

    final updatedPaths = Set<String>.of(_favoriteTrackPaths);
    if (!updatedPaths.add(track.path)) {
      updatedPaths.remove(track.path);
    }
    setState(() => _isSavingFavorites = true);
    try {
      await _favoriteService.saveFavoritePaths(updatedPaths);
      if (mounted) {
        setState(() => _favoriteTrackPaths = updatedPaths);
      }
    } on FileSystemException catch (error) {
      _showMessage('Could not save favorites: ${error.message}');
    } on FormatException catch (error) {
      _showMessage('Could not save favorites: ${error.message}');
    } finally {
      if (mounted) {
        setState(() => _isSavingFavorites = false);
      }
    }
  }

  ButtonStyle get _playerButtonStyle => IconButton.styleFrom(
    padding: EdgeInsets.zero,
    minimumSize: const Size.square(48),
    overlayColor: lime.withValues(alpha: 0.16),
  );

  ButtonStyle get _compactPlayerButtonStyle => IconButton.styleFrom(
    padding: EdgeInsets.zero,
    minimumSize: const Size.square(36),
    overlayColor: lime.withValues(alpha: 0.16),
  );

  Future<String?> _askPlaylistName({
    required String title,
    String initialName = '',
  }) async {
    return showDialog<String>(
      context: context,
      builder: (dialogContext) =>
          PlaylistNameDialog(title: title, initialName: initialName),
    );
  }

  bool _playlistNameExists(String name, {String? exceptId}) {
    return _playlists.any(
      (playlist) =>
          playlist.id != exceptId &&
          playlist.name.toLowerCase() == name.toLowerCase(),
    );
  }

  MusicPlaylist? _playlistWithId(String? id) {
    if (id == null) {
      return null;
    }
    for (final playlist in _playlists) {
      if (playlist.id == id) {
        return playlist;
      }
    }
    return null;
  }

  Future<MusicPlaylist?> _createPlaylist({bool open = true}) async {
    await _playlistsReady;
    if (!mounted) {
      return null;
    }
    final name = await _askPlaylistName(title: 'Create playlist');
    if (name == null) {
      return null;
    }
    if (_playlistNameExists(name)) {
      _showMessage('A playlist with that name already exists.');
      return null;
    }

    final playlist = MusicPlaylist(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: name,
      tracks: const [],
    );
    if (!await _savePlaylists([..._playlists, playlist])) {
      return null;
    }
    if (open && mounted) {
      setState(() {
        selectedMenu = _playlistsMenu;
        _activePlaylistId = playlist.id;
      });
    }
    return playlist;
  }

  Future<void> _renamePlaylist(MusicPlaylist playlist) async {
    await _playlistsReady;
    if (!mounted) {
      return;
    }
    final currentPlaylist = _playlistWithId(playlist.id);
    if (currentPlaylist == null) {
      return;
    }
    final name = await _askPlaylistName(
      title: 'Rename playlist',
      initialName: currentPlaylist.name,
    );
    if (name == null || name == currentPlaylist.name) {
      return;
    }
    if (_playlistNameExists(name, exceptId: currentPlaylist.id)) {
      _showMessage('A playlist with that name already exists.');
      return;
    }

    final updated = _playlists
        .map(
          (item) => item.id == currentPlaylist.id
              ? MusicPlaylist(id: item.id, name: name, tracks: item.tracks)
              : item,
        )
        .toList();
    await _savePlaylists(updated);
  }

  Future<void> _deletePlaylist(MusicPlaylist playlist) async {
    await _playlistsReady;
    if (!mounted) {
      return;
    }
    final currentPlaylist = _playlistWithId(playlist.id);
    if (currentPlaylist == null) {
      return;
    }
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete playlist?'),
        content: Text(
          'Delete "${currentPlaylist.name}" and its saved song list?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (shouldDelete != true) {
      return;
    }

    final updated = _playlists
        .where((item) => item.id != currentPlaylist.id)
        .toList();
    if (await _savePlaylists(updated) &&
        mounted &&
        _activePlaylistId == currentPlaylist.id) {
      setState(() => _activePlaylistId = null);
    }
  }

  void _openPlaylist(MusicPlaylist playlist) {
    setState(() {
      selectedMenu = _playlistsMenu;
      _activePlaylistId = playlist.id;
      _libraryTargetPlaylistId = null;
    });
  }

  Future<void> _addTrackToPlaylist(Track track) async {
    await _playlistsReady;
    if (!mounted) {
      return;
    }
    final preferredPlaylist = _playlistWithId(_libraryTargetPlaylistId);
    if (preferredPlaylist != null) {
      await _addTrackToSpecificPlaylist(preferredPlaylist, track);
      return;
    }

    const createNewPlaylist = '__create_new_playlist__';
    final selectedId = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Add song to playlist'),
        content: SizedBox(
          width: 340,
          height: 300,
          child: _playlists.isEmpty
              ? const Center(
                  child: Text(
                    'You do not have any playlists yet.',
                    textAlign: TextAlign.center,
                  ),
                )
              : ListView(
                  children: [
                    for (final playlist in _playlists)
                      ListTile(
                        leading: const Icon(Icons.queue_music),
                        title: Text(playlist.name),
                        onTap: () => Navigator.pop(dialogContext, playlist.id),
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.pop(dialogContext, createNewPlaylist),
            icon: const Icon(Icons.add),
            label: const Text('Create playlist'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (selectedId == null) {
      return;
    }
    if (selectedId == createNewPlaylist) {
      final playlist = await _createPlaylist(open: false);
      if (playlist != null) {
        await _addTrackToSpecificPlaylist(playlist, track);
      }
      return;
    }

    final playlist = _playlistWithId(selectedId);
    if (playlist != null) {
      await _addTrackToSpecificPlaylist(playlist, track);
    }
  }

  Future<void> _addTrackToSpecificPlaylist(
    MusicPlaylist playlist,
    Track track,
  ) async {
    await _playlistsReady;
    if (!mounted) {
      return;
    }
    final currentPlaylist = _playlistWithId(playlist.id);
    if (currentPlaylist == null) {
      return;
    }
    if (currentPlaylist.tracks.any((item) => item.path == track.path)) {
      _showMessage('This song is already in "${currentPlaylist.name}".');
      return;
    }

    final updated = _playlists
        .map(
          (item) => item.id == currentPlaylist.id
              ? MusicPlaylist(
                  id: item.id,
                  name: item.name,
                  tracks: [...currentPlaylist.tracks, track],
                )
              : item,
        )
        .toList();
    await _savePlaylists(updated);
  }

  Future<void> _removeTrackFromPlaylist(
    MusicPlaylist playlist,
    Track track,
  ) async {
    await _playlistsReady;
    if (!mounted) {
      return;
    }
    final currentPlaylist = _playlistWithId(playlist.id);
    if (currentPlaylist == null) {
      return;
    }
    final updated = _playlists
        .map(
          (item) => item.id == currentPlaylist.id
              ? MusicPlaylist(
                  id: item.id,
                  name: item.name,
                  tracks: currentPlaylist.tracks
                      .where((savedTrack) => savedTrack.path != track.path)
                      .toList(),
                )
              : item,
        )
        .toList();
    await _savePlaylists(updated);
  }

  void _showLibraryForPlaylist(MusicPlaylist playlist) {
    setState(() {
      selectedMenu = _libraryMenu;
      _activePlaylistId = null;
      _libraryTargetPlaylistId = playlist.id;
    });
  }

  void _showMessage(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _selectMenu(int menu) {
    setState(() {
      selectedMenu = menu;
      _hasOpenedSpotify |= menu == _spotifyMenu;
      _activePlaylistId = null;
      _libraryTargetPlaylistId = null;
    });
  }

  Widget glassPanel({
    required Widget child,
    double radius = EucaRadii.medium,
    Color color = EucaColors.surface,
  }) {
    return AuroraSurface(radius: radius, color: color, child: child);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _isDynamicMode ? Colors.transparent : null,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Offstage(
            offstage: _isDynamicMode,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final normalSize = _isDynamicMode
                    ? const Size(1280, 720)
                    : constraints.biggest;
                return OverflowBox(
                  alignment: Alignment.topLeft,
                  minWidth: normalSize.width,
                  maxWidth: normalSize.width,
                  minHeight: normalSize.height,
                  maxHeight: normalSize.height,
                  child: _normalLayout(),
                );
              },
            ),
          ),
          if (_isDynamicMode) Positioned.fill(child: _dynamicPlayer()),
        ],
      ),
    );
  }

  bool get _isSpotifyBridgeActive =>
      selectedMenu == _spotifyMenu ||
      (_isDynamicMode &&
          (_isSpotifySource || _spotifyPlayback.isConnected));

  Widget _normalLayout() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compactSidebar = constraints.maxWidth < 520;
        final sidebarWidth = compactSidebar
            ? (constraints.maxWidth < 360 ? 48.0 : 58.0)
            : constraints.maxWidth < 760
            ? 165.0
            : 205.0;
        final horizontalPadding = constraints.maxWidth < 400 ? 8.0 : 14.0;
        final verticalPadding = constraints.maxHeight < 560 ? 8.0 : 14.0;
        return Stack(
          fit: StackFit.expand,
          children: [
            _background(),
            SafeArea(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: horizontalPadding,
                  vertical: verticalPadding,
                ),
                child: Column(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          SizedBox(
                            width: sidebarWidth,
                            child: _sidebar(compact: compactSidebar),
                          ),
                          SizedBox(width: compactSidebar ? 8 : 12),
                          Expanded(
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (selectedMenu != _spotifyMenu)
                                  _mainContent(),
                                if (_hasOpenedSpotify)
                                  TickerMode(
                                    enabled: _isSpotifyBridgeActive,
                                    child: Offstage(
                                      offstage:
                                          selectedMenu != _spotifyMenu ||
                                          _isDynamicMode,
                                      child: SpotifyControllerView(
                                        service: _spotifyService ??=
                                            widget.spotifyService ??
                                            SpotifyService(),
                                        isActive: _isSpotifyBridgeActive,
                                        playerBridge: _spotifyPlayerBridge,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          if (constraints.maxWidth > 1050)
                            SizedBox(width: 225, child: _rightPanel()),
                        ],
                      ),
                    ),
                    SizedBox(height: constraints.maxHeight < 560 ? 7 : 12),
                    _bottomPlayer(),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _dynamicPlayer() {
    if (!_isSpotifySource) {
      return StreamBuilder<bool>(
        stream: _audioPlayer?.playingStream,
        initialData: _audioPlayer?.isPlaying ?? false,
        builder: (context, snapshot) =>
            _buildDynamicPlayer(snapshot.data ?? false),
      );
    }
    return _buildDynamicPlayer(_spotifyPlayback.isPlaying);
  }

  Widget _buildDynamicPlayer(bool isPlaying) {
    final canControl = _isSpotifySource
        ? _spotifyPlayback.canControl
        : _hasUniversalTrack;
    return DynamicModeView(
      key: const ValueKey('dynamic-mode-view'),
      trackTitle: _universalTrackTitle,
      artist: _universalTrackArtist,
      source: _sourceLabel,
      isPlaying: isPlaying,
      artwork: _currentArtwork(),
      progressControl: _progressSlider(),
      volume: _universalVolume,
      onVolumeChanged: _canChangeUniversalVolume ? _setUniversalVolume : null,
      onPrevious: canControl
          ? () {
              if (_isSpotifySource) {
                unawaited(_spotifyPlayerBridge.onPrevious?.call());
              } else {
                unawaited(_runPlaybackAction(_player.seekToPrevious));
              }
            }
          : null,
      onPlayPause: canControl
          ? () {
              if (_isSpotifySource) {
                unawaited(_spotifyPlayerBridge.onTogglePlayback?.call());
              } else {
                unawaited(_togglePlayback());
              }
            }
          : null,
      onNext: canControl
          ? () {
              if (_isSpotifySource) {
                unawaited(_spotifyPlayerBridge.onNext?.call());
              } else if (_audioPlayer?.hasNext ?? false) {
                unawaited(_runPlaybackAction(_player.seekToNext));
              }
            }
          : null,
      onRestore: () => unawaited(_setDynamicMode(false)),
      onResize: _resizeDynamicWindow,
      onDragStart: _startDynamicWindowDrag,
    );
  }

  Widget _background() {
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.asset('assets/images/aurora.png', fit: BoxFit.cover),
        Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xCC080E1C), Color(0xAA10132B), Color(0xE608121A)],
              stops: [0, 0.52, 1],
            ),
          ),
        ),
        const Positioned(
          top: -150,
          right: -120,
          child: _AuroraGlow(color: EucaColors.violet),
        ),
        const Positioned(
          bottom: -190,
          left: -150,
          child: _AuroraGlow(color: EucaColors.teal),
        ),
      ],
    );
  }

  Widget _sidebar({bool compact = false}) {
    return glassPanel(
      color: const Color(0x42102D2D),
      child: Padding(
        padding: EdgeInsets.all(compact ? 4 : 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (compact)
              const Center(
                child: Icon(Icons.graphic_eq_rounded, color: lime, size: 30),
              )
            else ...[
              const Row(
                children: [
                  Icon(Icons.graphic_eq_rounded, color: lime, size: 30),
                  SizedBox(width: 10),
                  Text(
                    'EUCA',
                    style: TextStyle(
                      fontSize: 23,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 3,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'YOUR MUSIC SPACE',
                style: TextStyle(
                  color: Colors.white54,
                  fontSize: 9,
                  letterSpacing: 2,
                ),
              ),
            ],
            SizedBox(height: compact ? 20 : 38),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _label('MENU'),
                    const SizedBox(height: 12),
                    ...List.generate(menus.length, (index) {
                      final active = selectedMenu == index;
                      return _navigationMenuItem(
                        menus[index].$1,
                        menus[index].$2,
                        active: active,
                        onTap: () => _selectMenu(index),
                        compact: compact,
                      );
                    }),
                    _navigationMenuItem(
                      Icons.headphones_rounded,
                      'Spotify',
                      active: selectedMenu == _spotifyMenu,
                      onTap: () => _selectMenu(_spotifyMenu),
                      compact: compact,
                    ),
                    const SizedBox(height: 28),
                    _label('YOUR COLLECTION'),
                    const SizedBox(height: 15),
                    _sideItem(
                      Icons.favorite_border,
                      'Liked Songs',
                      active: selectedMenu == _likedSongsMenu,
                      onTap: () => _selectMenu(_likedSongsMenu),
                      compact: compact,
                    ),
                    _sideItem(
                      Icons.history,
                      'Recently Played',
                      active: selectedMenu == _recentlyPlayedMenu,
                      onTap: () => _selectMenu(_recentlyPlayedMenu),
                      compact: compact,
                    ),
                    _sideItem(
                      Icons.album_outlined,
                      'Albums',
                      active: selectedMenu == _albumsMenu,
                      onTap: () => _selectMenu(_albumsMenu),
                      compact: compact,
                    ),
                    const SizedBox(height: 25),
                    _label('PLAYLISTS'),
                    const SizedBox(height: 15),
                    _sideItem(
                      Icons.add,
                      'Create Playlist',
                      onTap: _isLoadingPlaylists
                          ? null
                          : () => _createPlaylist(),
                      compact: compact,
                    ),
                    if (_playlists.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 12, left: 8),
                        child: Text(
                          'No playlists yet',
                          style: TextStyle(color: Colors.white38, fontSize: 10),
                        ),
                      )
                    else
                      for (final playlist in _playlists)
                        _playlistSidebarItem(playlist, compact: compact),
                  ],
                ),
              ),
            ),
            const Divider(color: Colors.white12),
            const SizedBox(height: 8),
            if (compact)
              Column(
                children: [
                  const Tooltip(
                    message: 'EUCA Player',
                    child: Icon(Icons.circle, color: lime, size: 8),
                  ),
                  if (_dynamicWindowManager.isSupported)
                    IconButton(
                      key: const ValueKey('dynamic-mode-entry'),
                      tooltip: 'Dynamic Mode',
                      onPressed: () => unawaited(_setDynamicMode(true)),
                      constraints: const BoxConstraints.tightFor(
                        width: 34,
                        height: 34,
                      ),
                      padding: EdgeInsets.zero,
                      icon: const Icon(
                        Icons.picture_in_picture_alt_rounded,
                        size: 17,
                      ),
                    ),
                ],
              )
            else
              Row(
                children: [
                  const Icon(Icons.circle, color: lime, size: 8),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'EUCA Player',
                      style: TextStyle(color: Colors.white54, fontSize: 10),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (_dynamicWindowManager.isSupported)
                    IconButton(
                      key: const ValueKey('dynamic-mode-entry'),
                      tooltip: 'Dynamic Mode',
                      onPressed: () => unawaited(_setDynamicMode(true)),
                      constraints: const BoxConstraints.tightFor(
                        width: 36,
                        height: 36,
                      ),
                      padding: EdgeInsets.zero,
                      icon: const Icon(
                        Icons.picture_in_picture_alt_rounded,
                        size: 17,
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _label(String text) {
    return Text(
      text,
      style: const TextStyle(
        color: Colors.white38,
        fontSize: 9,
        letterSpacing: 1.8,
        fontWeight: FontWeight.bold,
      ),
    );
  }

  TextStyle _menuTextStyle(bool active) => TextStyle(
    fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
    color: active ? Colors.white : Colors.white70,
    fontSize: 12,
    fontWeight: FontWeight.normal,
    fontStyle: FontStyle.normal,
    letterSpacing: 0,
    height: 1,
  );

  Widget _navigationMenuItem(
    IconData icon,
    String title, {
    required bool active,
    required VoidCallback onTap,
    bool compact = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Semantics(
        key: ValueKey('navigation-$title'),
        label: title,
        button: true,
        selected: active,
        child: InkWell(
          borderRadius: BorderRadius.circular(EucaRadii.small),
          hoverColor: Colors.white.withValues(alpha: 0.045),
          splashColor: EucaColors.cyan.withValues(alpha: 0.08),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 0 : 12,
              vertical: 12,
            ),
            decoration: BoxDecoration(
              color: active
                  ? EucaColors.cyan.withValues(alpha: 0.12)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(EucaRadii.small),
              border: Border.all(
                color: active
                    ? EucaColors.cyan.withValues(alpha: 0.2)
                    : Colors.transparent,
              ),
            ),
            child: Row(
              mainAxisAlignment: compact
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              children: [
                Tooltip(
                  message: compact ? title : '',
                  child: Icon(
                    icon,
                    size: 19,
                    color: active ? EucaColors.cyan : EucaColors.secondaryText,
                  ),
                ),
                if (!compact) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.start,
                      style: _menuTextStyle(active),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sideItem(
    IconData icon,
    String title, {
    VoidCallback? onTap,
    bool active = false,
    TextStyle? titleStyle,
    bool compact = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 15),
      child: Semantics(
        key: ValueKey('navigation-$title'),
        label: title,
        button: true,
        selected: active,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          hoverColor: Colors.white.withValues(alpha: 0.045),
          splashColor: EucaColors.cyan.withValues(alpha: 0.08),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: active ? lime.withValues(alpha: 0.13) : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisAlignment: compact
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              children: [
                Tooltip(
                  message: compact ? title : '',
                  child: Icon(
                    icon,
                    size: 17,
                    color: active ? lime : Colors.white60,
                  ),
                ),
                if (!compact) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.start,
                      style:
                          titleStyle ??
                          TextStyle(
                            color: active ? Colors.white : Colors.white70,
                            fontSize: 11,
                          ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _playlistSidebarItem(MusicPlaylist playlist, {bool compact = false}) {
    final active = selectedMenu == 3 && _activePlaylistId == playlist.id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Semantics(
        key: ValueKey('navigation-playlist-${playlist.id}'),
        label: playlist.name,
        button: true,
        selected: active,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          hoverColor: Colors.white.withValues(alpha: 0.045),
          splashColor: EucaColors.cyan.withValues(alpha: 0.08),
          onTap: () => _openPlaylist(playlist),
          child: Container(
            padding: compact
                ? EdgeInsets.zero
                : const EdgeInsets.only(left: 8, right: 2),
            decoration: BoxDecoration(
              color: active ? lime.withValues(alpha: 0.13) : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisAlignment: compact
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              children: [
                Tooltip(
                  message: compact ? playlist.name : '',
                  child: Icon(
                    Icons.queue_music,
                    size: 16,
                    color: active ? lime : Colors.white60,
                  ),
                ),
                if (!compact) ...[
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      playlist.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: active ? Colors.white : Colors.white70,
                        fontSize: 10,
                      ),
                    ),
                  ),
                ],
                if (!compact)
                  PopupMenuButton<String>(
                    tooltip: 'Playlist options',
                    onSelected: (action) {
                      if (action == 'rename') {
                        _renamePlaylist(playlist);
                      } else {
                        _deletePlaylist(playlist);
                      }
                    },
                    itemBuilder: (context) => const [
                      PopupMenuItem(value: 'rename', child: Text('Rename')),
                      PopupMenuItem(value: 'delete', child: Text('Delete')),
                    ],
                    icon: const Icon(
                      Icons.more_vert,
                      size: 16,
                      color: Colors.white54,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 34,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Track> _tracksForPaths(Iterable<String> paths) {
    final tracksByPath = {for (final track in _tracks) track.path: track};
    return paths.map((path) => tracksByPath[path]).whereType<Track>().toList();
  }

  Widget _mainContent() {
    if (selectedMenu == _searchMenu) {
      return MusicLibraryView(
        key: const ValueKey('search-library'),
        title: 'Search',
        searchHint: 'Search your music library',
        tracks: _tracks,
        onTrackSelected: _playTrack,
        onAddTrackToPlaylist: (track) => _addTrackToPlaylist(track),
      );
    }

    if (selectedMenu == _libraryMenu) {
      return MusicLibraryView(
        tracks: _tracks,
        onTrackSelected: _playTrack,
        onAddTrackToPlaylist: (track) => _addTrackToPlaylist(track),
      );
    }

    if (selectedMenu == _likedSongsMenu) {
      final likedTracks = _tracks
          .where((track) => _favoriteTrackPaths.contains(track.path))
          .toList();
      return MusicLibraryView(
        key: const ValueKey('liked-songs-library'),
        title: 'Liked Songs',
        searchHint: 'Search liked songs',
        emptyMessage: _isLoadingFavorites
            ? 'Loading liked songs...'
            : _tracks.isEmpty
            ? 'Choose a music folder to see liked songs.'
            : 'No liked songs yet.',
        tracks: likedTracks,
        onTrackSelected: (track) => _playQueueTrack(likedTracks, track),
        onAddTrackToPlaylist: (track) => _addTrackToPlaylist(track),
        preserveTrackOrder: true,
        showSort: false,
      );
    }

    if (selectedMenu == _recentlyPlayedMenu) {
      return MusicLibraryView(
        key: const ValueKey('recently-played-library'),
        title: 'Recently Played',
        searchHint: 'Search recently played',
        emptyMessage: _isLoadingRecentlyPlayed
            ? 'Loading recently played history...'
            : 'No recently played tracks yet.',
        tracks: _tracksForPaths(_recentTrackPaths),
        onTrackSelected: (track) =>
            _playQueueTrack(_tracksForPaths(_recentTrackPaths), track),
        onAddTrackToPlaylist: (track) => _addTrackToPlaylist(track),
        preserveTrackOrder: true,
        showSort: false,
      );
    }

    if (selectedMenu == _albumsMenu) {
      return AlbumsView(
        tracks: _tracks,
        onTrackSelected: _playTrack,
        onAddTrackToPlaylist: (track) => _addTrackToPlaylist(track),
      );
    }

    if (selectedMenu == _playlistsMenu) {
      return PlaylistView(
        playlists: _playlists,
        isLoading: _isLoadingPlaylists,
        activePlaylistId: _activePlaylistId,
        onCreatePlaylist: () => _createPlaylist(),
        onOpenPlaylist: _openPlaylist,
        onBack: () => setState(() => _activePlaylistId = null),
        onRenamePlaylist: _renamePlaylist,
        onDeletePlaylist: _deletePlaylist,
        onPlayPlaylist: _playPlaylist,
        onPlayTrack: _playTrackInPlaylist,
        onAddSongs: _showLibraryForPlaylist,
        onRemoveTrack: _removeTrackFromPlaylist,
      );
    }

    if (selectedMenu == _settingsMenu) {
      return SettingsView(
        musicFolderPath: _selectedFolder,
        defaultVolume: _settings.defaultVolume,
        isLoading: _isLoadingSettings,
        isScanning: _isScanning,
        onChooseFolder: _chooseMusicFolder,
        onRescanLibrary: _rescanMusicLibrary,
        onDefaultVolumeChanged: _setDefaultVolume,
        onResetSettings: _resetSettings,
      );
    }

    return _homeDashboard();
  }

  Widget _homeDashboard() {
    final recentTracks = _tracksForPaths(_recentTrackPaths);
    return Column(
      children: [
        _header(),
        const SizedBox(height: EucaSpace.md),
        Expanded(
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: _welcomeCard()),
              const SliverToBoxAdapter(child: SizedBox(height: EucaSpace.lg)),
              SliverToBoxAdapter(child: _homeSection('Quick access')),
              const SliverToBoxAdapter(child: SizedBox(height: EucaSpace.sm)),
              SliverToBoxAdapter(child: _quickAccess()),
              const SliverToBoxAdapter(child: SizedBox(height: EucaSpace.lg)),
              SliverToBoxAdapter(
                child: _homeSection(
                  'Recently played',
                  trailing: TextButton(
                    onPressed: () => _selectMenu(_recentlyPlayedMenu),
                    child: const Text('View all'),
                  ),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: EucaSpace.sm)),
              SliverToBoxAdapter(
                child: recentTracks.isEmpty
                    ? _emptyDashboardCard(
                        _isLoadingRecentlyPlayed
                            ? 'Loading your listening history...'
                            : 'Tracks you play will appear here.',
                        icon: Icons.history_rounded,
                      )
                    : Column(
                        children: recentTracks
                            .take(4)
                            .map((track) => _recentItem(track, recentTracks))
                            .toList(),
                      ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: EucaSpace.lg)),
              SliverToBoxAdapter(child: _homeSection('Your playlists')),
              const SliverToBoxAdapter(child: SizedBox(height: EucaSpace.sm)),
              SliverToBoxAdapter(child: _playlistHighlights()),
              const SliverToBoxAdapter(child: SizedBox(height: EucaSpace.lg)),
              SliverToBoxAdapter(
                child: _homeSection(
                  'From your library',
                  trailing: TextButton(
                    onPressed: () => _selectMenu(_libraryMenu),
                    child: const Text('Open library'),
                  ),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: EucaSpace.sm)),
              SliverToBoxAdapter(child: _localHighlights()),
              const SliverToBoxAdapter(child: SizedBox(height: EucaSpace.lg)),
              SliverToBoxAdapter(
                child: _homeSection(
                  'Local Music',
                  trailing: OutlinedButton.icon(
                    onPressed: _isScanning ? null : _chooseMusicFolder,
                    icon: const Icon(Icons.folder_open_rounded, size: 16),
                    label: Text(
                      _selectedFolder == null ? 'Choose folder' : 'Change',
                    ),
                  ),
                ),
              ),
              if (_selectedFolder != null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      _selectedFolder!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ),
              if (_metadataErrorCount > 0)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(
                      'Metadata could not be read for $_metadataErrorCount file(s).',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ),
              if (_failedFolderCount > 0)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Could not scan $_failedFolderCount subfolder(s).',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: EucaSpace.sm)),
              _trackListSliver(),
              const SliverToBoxAdapter(child: SizedBox(height: EucaSpace.xl)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _header() {
    return Row(
      children: [
        Expanded(
          child: Text(
            'YOUR MUSIC SPACE',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: EucaColors.cyan,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.8,
            ),
          ),
        ),
        IconButton(
          tooltip: 'Search local music',
          onPressed: () => _selectMenu(_searchMenu),
          icon: const Icon(Icons.search_rounded),
          style: IconButton.styleFrom(
            backgroundColor: EucaColors.surface,
            foregroundColor: EucaColors.cyan,
          ),
        ),
      ],
    );
  }

  Widget _welcomeCard() {
    final currentTrack = _currentTrack;
    return AuroraSurface(
      radius: EucaRadii.large,
      color: const Color(0xB21B2944),
      padding: const EdgeInsets.all(EucaSpace.lg),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 430;
          final artwork = currentTrack?.artwork;
          return Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _greeting(),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: EucaColors.cyan,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: EucaSpace.xs),
                    Text(
                      'Good to have you here.',
                      maxLines: 2,
                      style: Theme.of(context).textTheme.headlineMedium
                          ?.copyWith(fontSize: compact ? 22 : 28),
                    ),
                    const SizedBox(height: EucaSpace.xs),
                    Text(
                      currentTrack == null
                          ? 'Pick up where you left off or explore your library.'
                          : 'Now playing ${currentTrack.title} by ${currentTrack.artist}.',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: EucaSpace.md),
                    FilledButton.icon(
                      onPressed: _tracks.isEmpty
                          ? _chooseMusicFolder
                          : () => _selectMenu(_libraryMenu),
                      icon: Icon(
                        _tracks.isEmpty
                            ? Icons.folder_open
                            : Icons.library_music,
                        size: 18,
                      ),
                      label: Text(
                        _tracks.isEmpty ? 'Choose folder' : 'Explore library',
                      ),
                    ),
                  ],
                ),
              ),
              if (!compact) ...[
                const SizedBox(width: EucaSpace.md),
                Container(
                  width: 116,
                  height: 116,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: EucaColors.backgroundSoft,
                    borderRadius: BorderRadius.circular(EucaRadii.medium),
                    border: Border.all(color: EucaColors.border),
                  ),
                  child: artwork == null
                      ? const Icon(
                          Icons.graphic_eq_rounded,
                          size: 48,
                          color: EucaColors.violet,
                        )
                      : Image.memory(
                          artwork,
                          fit: BoxFit.cover,
                          cacheWidth: 232,
                          cacheHeight: 232,
                        ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'GOOD MORNING';
    if (hour < 18) return 'GOOD AFTERNOON';
    return 'GOOD EVENING';
  }

  Widget _homeSection(String title, {Widget? trailing}) {
    return AuroraSectionHeading(title: title, trailing: trailing);
  }

  Widget _emptyDashboardCard(String message, {required IconData icon}) {
    return AuroraSurface(
      padding: const EdgeInsets.all(EucaSpace.md),
      child: Row(
        children: [
          Icon(icon, color: EucaColors.subduedText, size: 20),
          const SizedBox(width: EucaSpace.sm),
          Expanded(
            child: Text(message, style: Theme.of(context).textTheme.bodySmall),
          ),
        ],
      ),
    );
  }

  Widget _quickAccess() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cardWidth = constraints.maxWidth < 440
            ? constraints.maxWidth
            : (constraints.maxWidth - EucaSpace.sm) / 2;
        final cards = [
          _QuickAccessItem(
            title: 'Your Library',
            detail: '${_tracks.length} local tracks',
            icon: Icons.library_music_rounded,
            onTap: () => _selectMenu(_libraryMenu),
          ),
          _QuickAccessItem(
            title: 'Liked Songs',
            detail: '${_favoriteTrackPaths.length} favorites',
            icon: Icons.favorite_rounded,
            onTap: () => _selectMenu(_likedSongsMenu),
          ),
          _QuickAccessItem(
            title: 'Playlists',
            detail: '${_playlists.length} playlists',
            icon: Icons.queue_music_rounded,
            onTap: () => _selectMenu(_playlistsMenu),
          ),
          _QuickAccessItem(
            title: 'Spotify',
            detail: 'Connect and listen',
            icon: Icons.headphones_rounded,
            onTap: () => _selectMenu(_spotifyMenu),
          ),
        ];
        return Wrap(
          spacing: EucaSpace.sm,
          runSpacing: EucaSpace.sm,
          children: cards.map((item) {
            return SizedBox(
              width: cardWidth,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(EucaRadii.medium),
                  onTap: item.onTap,
                  child: AuroraSurface(
                    radius: EucaRadii.medium,
                    padding: const EdgeInsets.all(EucaSpace.md),
                    child: Row(
                      children: [
                        Icon(item.icon, color: EucaColors.cyan, size: 21),
                        const SizedBox(width: EucaSpace.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              Text(
                                item.detail,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _playlistHighlights() {
    if (_playlists.isEmpty) {
      return _emptyDashboardCard(
        _isLoadingPlaylists
            ? 'Loading your playlists...'
            : 'Create a playlist to keep your favorite music together.',
        icon: Icons.queue_music_rounded,
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final cardWidth = constraints.maxWidth < 440
            ? constraints.maxWidth
            : (constraints.maxWidth - EucaSpace.sm) / 2;
        return Wrap(
          spacing: EucaSpace.sm,
          runSpacing: EucaSpace.sm,
          children: _playlists.take(4).map((playlist) {
            final track = playlist.tracks.firstOrNull;
            return SizedBox(
              width: cardWidth,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(EucaRadii.medium),
                  onTap: () => _openPlaylist(playlist),
                  child: AuroraSurface(
                    radius: EucaRadii.medium,
                    padding: const EdgeInsets.all(EucaSpace.sm),
                    child: Row(
                      children: [
                        _smallTrackArtwork(track),
                        const SizedBox(width: EucaSpace.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                playlist.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              Text(
                                '${playlist.tracks.length} songs',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Play ${playlist.name}',
                          onPressed: playlist.tracks.isEmpty
                              ? null
                              : () => _playPlaylist(playlist),
                          icon: const Icon(
                            Icons.play_circle_fill_rounded,
                            color: EucaColors.cyan,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _localHighlights() {
    if (_tracks.isEmpty) {
      return _emptyDashboardCard(
        _isScanning
            ? 'Scanning your local music folder...'
            : 'Add a folder to see your music here.',
        icon: Icons.folder_open_rounded,
      );
    }
    return SizedBox(
      height: 156,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _tracks.length.clamp(0, 8).toInt(),
        separatorBuilder: (context, index) =>
            const SizedBox(width: EucaSpace.sm),
        itemBuilder: (context, index) {
          final track = _tracks[index];
          return SizedBox(
            width: 122,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(EucaRadii.medium),
                onTap: () => _playTrack(track),
                child: AuroraSurface(
                  radius: EucaRadii.medium,
                  padding: const EdgeInsets.all(EucaSpace.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: SizedBox(
                          width: double.infinity,
                          child: _smallTrackArtwork(track, size: 68),
                        ),
                      ),
                      const SizedBox(height: EucaSpace.xs),
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _smallTrackArtwork(Track? track, {double size = 48}) {
    final artwork = track?.artwork;
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: EucaColors.backgroundSoft,
        borderRadius: BorderRadius.circular(EucaRadii.small),
      ),
      child: artwork == null
          ? Icon(Icons.album_rounded, color: EucaColors.violet, size: size * .5)
          : Image.memory(
              artwork,
              fit: BoxFit.cover,
              cacheWidth: (size * 2).round(),
              cacheHeight: (size * 2).round(),
              errorBuilder: (context, error, stackTrace) => Icon(
                Icons.album_rounded,
                color: EucaColors.violet,
                size: size * .5,
              ),
            ),
    );
  }

  Widget _trackListSliver() {
    if (_isScanning) {
      return SliverToBoxAdapter(
        child: glassPanel(
          radius: 13,
          child: const Padding(
            padding: EdgeInsets.all(18),
            child: Center(child: CircularProgressIndicator(color: lime)),
          ),
        ),
      );
    }

    if (_tracks.isEmpty) {
      return SliverToBoxAdapter(
        child: glassPanel(
          radius: 13,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 25),
            child: Center(
              child: Column(
                children: [
                  const Icon(
                    Icons.library_music_outlined,
                    color: Colors.white54,
                    size: 30,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _selectedFolder == null
                        ? 'Choose a folder to scan your music.'
                        : 'No supported audio files found.',
                    style: const TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return DecoratedSliver(
      decoration: BoxDecoration(
        color: EucaColors.surface,
        borderRadius: BorderRadius.circular(EucaRadii.medium),
        border: Border.all(color: EucaColors.border),
      ),
      sliver: SliverPadding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        sliver: SliverList.builder(
          itemCount: _tracks.length,
          itemBuilder: (context, index) {
            final track = _tracks[index];
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              child: InkWell(
                borderRadius: BorderRadius.circular(9),
                onTap: () => _playTrack(track),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 24,
                        child: Text(
                          '${index + 1}'.padLeft(2, '0'),
                          style: const TextStyle(
                            color: Colors.white38,
                            fontSize: 10,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _smallTrackArtwork(track, size: 40),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: EucaColors.text,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${track.artist} • ${track.album}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: EucaColors.secondaryText,
                                fontSize: 9,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _formatDuration(track.duration),
                        style: const TextStyle(
                          color: EucaColors.subduedText,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  String _formatDuration(Duration? duration) {
    if (duration == null) {
      return '--:--';
    }

    final totalSeconds = duration.inSeconds;
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    final minutes = ((totalSeconds ~/ 60) % 60).toString().padLeft(2, '0');
    final hours = totalSeconds ~/ 3600;
    return hours > 0
        ? '$hours:$minutes:$seconds'
        : '${(totalSeconds ~/ 60).toString().padLeft(2, '0')}:$seconds';
  }

  Widget _rightPanel() {
    final recentTracks = _tracksForPaths(_recentTrackPaths);
    return glassPanel(
      color: EucaColors.surfaceStrong,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const CircleAvatar(
                  radius: 17,
                  backgroundColor: Color(0xFF416D70),
                  child: Icon(Icons.person, size: 20),
                ),
                const SizedBox(width: 9),
                const Expanded(
                  child: Text(
                    'EUCA Player',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11),
                  ),
                ),
                const Icon(Icons.more_vert, size: 18),
              ],
            ),
            const SizedBox(height: 32),
            const Text(
              'Recently Played',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            const SizedBox(height: 17),
            if (recentTracks.isEmpty)
              Text(
                _isLoadingRecentlyPlayed
                    ? 'Loading history...'
                    : 'No recently played tracks yet.',
                style: const TextStyle(color: Colors.white54, fontSize: 10),
              )
            else
              for (final track in recentTracks.take(4))
                _recentItem(track, recentTracks),
            const SizedBox(height: 25),
            glassPanel(
              radius: 12,
              color: const Color(0x3321A68A),
              child: const SizedBox(
                height: 145,
                width: double.infinity,
                child: Center(
                  child: Icon(Icons.graphic_eq, size: 55, color: lime),
                ),
              ),
            ),
            const Spacer(),
            const Text(
              'MUSIC SOURCES',
              style: TextStyle(
                color: Colors.white38,
                fontSize: 9,
                letterSpacing: 1.5,
              ),
            ),
            const SizedBox(height: 15),
            _source(
              Icons.music_note,
              'Spotify Connect',
              onTap: () => _selectMenu(_spotifyMenu),
            ),
            _source(
              Icons.folder_outlined,
              'Local Music',
              onTap: _chooseMusicFolder,
            ),
          ],
        ),
      ),
    );
  }

  Widget _recentItem(Track track, List<Track> queue) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 15),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => _playQueueTrack(queue, track),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              Container(
                width: 35,
                height: 35,
                decoration: BoxDecoration(
                  color: const Color(0xFF34554E),
                  borderRadius: BorderRadius.circular(6),
                ),
                clipBehavior: Clip.antiAlias,
                child: track.artwork == null
                    ? const Icon(Icons.music_note, color: lime, size: 17)
                    : Image.memory(
                        track.artwork!,
                        fit: BoxFit.cover,
                        cacheWidth: 70,
                        cacheHeight: 70,
                        errorBuilder: (context, error, stackTrace) =>
                            const Icon(Icons.music_note, color: lime, size: 17),
                      ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      track.artist,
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
            ],
          ),
        ),
      ),
    );
  }

  Widget _source(IconData icon, String title, {VoidCallback? onTap}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Icon(icon, color: Colors.white60, size: 17),
              const SizedBox(width: 10),
              Text(title, style: const TextStyle(fontSize: 10)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bottomPlayer() {
    return glassPanel(
      radius: 15,
      color: const Color(0xCC102526),
      child: LayoutBuilder(
        builder: (context, constraints) => constraints.maxWidth < 620
            ? _compactBottomPlayer()
            : _wideBottomPlayer(),
      ),
    );
  }

  Widget _wideBottomPlayer() {
    return SizedBox(
      key: const ValueKey('universal-player-wide'),
      height: 108,
      child: Row(
        children: [
          const SizedBox(width: 15),
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: const Color(0xFF34554E),
              borderRadius: BorderRadius.circular(7),
            ),
            clipBehavior: Clip.antiAlias,
            child: _currentArtwork(),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _universalTrackTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11),
                ),
                const SizedBox(height: 4),
                Text(
                  '$_universalTrackArtist · $_sourceLabel',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white54, fontSize: 9),
                ),
              ],
            ),
          ),
          if (!_isSpotifySource)
            IconButton(
              tooltip: _currentTrack == null
                  ? 'No track playing'
                  : _favoriteTrackPaths.contains(_currentTrack!.path)
                  ? 'Remove from favorites'
                  : 'Add to favorites',
              onPressed:
                  _currentTrack == null ||
                      _isSavingFavorites ||
                      _isLoadingFavorites
                  ? null
                  : _toggleFavorite,
              style: _playerButtonStyle,
              icon: Icon(
                _currentTrack != null &&
                        _favoriteTrackPaths.contains(_currentTrack!.path)
                    ? Icons.favorite
                    : Icons.favorite_border,
                color:
                    _currentTrack != null &&
                        _favoriteTrackPaths.contains(_currentTrack!.path)
                    ? lime
                    : Colors.white60,
                size: 18,
              ),
            ),
          Expanded(
            flex: 4,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [_transportControls(), _progressSlider()],
            ),
          ),
          const Spacer(),
          IconButton(
            tooltip: _universalVolume == 0 ? 'Unmute' : 'Mute',
            onPressed: _canChangeUniversalVolume ? _toggleUniversalMute : null,
            style: _playerButtonStyle,
            icon: Icon(
              _universalVolume == 0
                  ? Icons.volume_off
                  : _universalVolume < 0.5
                  ? Icons.volume_down
                  : Icons.volume_up,
              size: 17,
              color: _universalVolume == 0 ? lime : Colors.white70,
            ),
          ),
          SizedBox(
            width: 100,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                overlayColor: lime.withValues(alpha: 0.16),
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              ),
              child: Tooltip(
                message: 'Volume',
                child: Slider(
                  key: const ValueKey('universal-volume'),
                  value: _universalVolume,
                  label: '${(_universalVolume * 100).round()}%',
                  onChanged: _canChangeUniversalVolume
                      ? _setUniversalVolume
                      : null,
                  activeColor: lime,
                  inactiveColor: Colors.white24,
                ),
              ),
            ),
          ),
          const SizedBox(width: 15),
        ],
      ),
    );
  }

  Widget _compactBottomPlayer() {
    final isFavorite =
        _currentTrack != null &&
        _favoriteTrackPaths.contains(_currentTrack!.path);
    return SizedBox(
      height: 146,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Column(
          children: [
            Expanded(
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: const Color(0xFF34554E),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: _currentArtwork(),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _universalTrackTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '$_universalTrackArtist · $_sourceLabel',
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
                  if (!_isSpotifySource)
                    IconButton(
                      tooltip: _currentTrack == null
                          ? 'No track playing'
                          : isFavorite
                          ? 'Remove from favorites'
                          : 'Add to favorites',
                      onPressed:
                          _currentTrack == null ||
                              _isSavingFavorites ||
                              _isLoadingFavorites
                          ? null
                          : _toggleFavorite,
                      style: _compactPlayerButtonStyle,
                      icon: Icon(
                        isFavorite ? Icons.favorite : Icons.favorite_border,
                        color: isFavorite ? lime : Colors.white60,
                        size: 17,
                      ),
                    ),
                  IconButton(
                    tooltip: _universalVolume == 0 ? 'Unmute' : 'Mute',
                    onPressed: _canChangeUniversalVolume
                        ? _toggleUniversalMute
                        : null,
                    style: _compactPlayerButtonStyle,
                    icon: Icon(
                      _universalVolume == 0
                          ? Icons.volume_off
                          : _universalVolume < 0.5
                          ? Icons.volume_down
                          : Icons.volume_up,
                      color: _universalVolume == 0 ? lime : Colors.white70,
                      size: 17,
                    ),
                  ),
                  SizedBox(
                    width: 72,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        overlayColor: lime.withValues(alpha: 0.16),
                        trackHeight: 3,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 6,
                        ),
                      ),
                      child: Tooltip(
                        message: 'Volume',
                        child: Slider(
                          key: const ValueKey('universal-volume'),
                          value: _universalVolume,
                          label: '${(_universalVolume * 100).round()}%',
                          onChanged: _canChangeUniversalVolume
                              ? _setUniversalVolume
                              : null,
                          activeColor: lime,
                          inactiveColor: Colors.white24,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 2),
            SizedBox(
              height: 48,
              child: Center(child: _transportControls(compact: true)),
            ),
            SizedBox(height: 24, child: _progressSlider()),
          ],
        ),
      ),
    );
  }

  Widget _currentArtwork() {
    if (_isSpotifySource) {
      final artworkUrl = _spotifyPlayback.track?.artworkUrl;
      if (artworkUrl == null || artworkUrl.isEmpty) {
        return const Icon(Icons.album, color: lime, size: 27);
      }
      return Image.network(
        artworkUrl,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) =>
            const Icon(Icons.album, color: lime, size: 27),
      );
    }
    final artwork = _currentTrack?.artwork;
    if (artwork == null) {
      return const Icon(Icons.album, color: lime, size: 27);
    }
    return Image.memory(
      artwork,
      fit: BoxFit.cover,
      errorBuilder: (context, error, stackTrace) =>
          const Icon(Icons.album, color: lime, size: 27),
    );
  }

  Widget _transportControls({bool compact = false}) {
    if (_isSpotifySource) {
      final buttonStyle = compact
          ? _compactPlayerButtonStyle
          : _playerButtonStyle;
      final enabled = _spotifyPlayback.canControl;
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: const ValueKey('universal-spotify-previous'),
            tooltip: 'Previous',
            onPressed: enabled
                ? () => unawaited(_spotifyPlayerBridge.onPrevious?.call())
                : null,
            style: buttonStyle,
            icon: const Icon(Icons.skip_previous, size: 23),
          ),
          Container(
            decoration: const BoxDecoration(
              color: lime,
              shape: BoxShape.circle,
            ),
            child: IconButton(
              key: const ValueKey('universal-spotify-play-pause'),
              onPressed: enabled
                  ? () =>
                        unawaited(_spotifyPlayerBridge.onTogglePlayback?.call())
                  : null,
              tooltip: _spotifyPlayback.isPlaying ? 'Pause' : 'Play',
              style: IconButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size.square(48),
                overlayColor: Colors.black.withValues(alpha: 0.14),
              ),
              icon: Icon(
                _spotifyPlayback.isPlaying ? Icons.pause : Icons.play_arrow,
                color: Colors.black,
                size: 22,
              ),
            ),
          ),
          IconButton(
            key: const ValueKey('universal-spotify-next'),
            tooltip: 'Next',
            onPressed: enabled
                ? () => unawaited(_spotifyPlayerBridge.onNext?.call())
                : null,
            style: buttonStyle,
            icon: const Icon(Icons.skip_next, size: 23),
          ),
        ],
      );
    }

    final buttonStyle = compact
        ? _compactPlayerButtonStyle
        : _playerButtonStyle;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        StreamBuilder<bool>(
          stream: _audioPlayer?.shuffleModeEnabledStream,
          initialData: _audioPlayer?.shuffleModeEnabled ?? false,
          builder: (context, snapshot) {
            final shuffleEnabled = snapshot.data ?? false;
            return IconButton(
              tooltip: shuffleEnabled ? 'Shuffle on' : 'Shuffle off',
              onPressed: !_hasUniversalTrack
                  ? null
                  : () => _runPlaybackAction(_player.toggleShuffle),
              style: buttonStyle,
              icon: Icon(
                Icons.shuffle,
                color: shuffleEnabled ? lime : Colors.white70,
                size: 17,
              ),
            );
          },
        ),
        IconButton(
          tooltip: 'Previous',
          onPressed: !_hasUniversalTrack
              ? null
              : () => _runPlaybackAction(_player.seekToPrevious),
          style: buttonStyle,
          icon: const Icon(Icons.skip_previous, size: 23),
        ),
        StreamBuilder<bool>(
          stream: _audioPlayer?.playingStream,
          initialData: _audioPlayer?.isPlaying ?? false,
          builder: (context, snapshot) {
            final isPlaying = snapshot.data ?? false;
            return Container(
              decoration: const BoxDecoration(
                color: lime,
                shape: BoxShape.circle,
              ),
              child: IconButton(
                onPressed: !_hasUniversalTrack ? null : _togglePlayback,
                tooltip: isPlaying ? 'Pause' : 'Play',
                style: IconButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size.square(48),
                  overlayColor: Colors.black.withValues(alpha: 0.14),
                ),
                icon: Icon(
                  isPlaying ? Icons.pause : Icons.play_arrow,
                  color: Colors.black,
                  size: 22,
                ),
              ),
            );
          },
        ),
        StreamBuilder<LoopMode>(
          stream: _audioPlayer?.loopModeStream,
          initialData: _audioPlayer?.loopMode ?? LoopMode.off,
          builder: (context, _) {
            return StreamBuilder<int?>(
              stream: _audioPlayer?.currentIndexStream,
              initialData: _audioPlayer?.currentIndex,
              builder: (context, _) {
                final canSkipNext =
                    _hasUniversalTrack && (_audioPlayer?.hasNext ?? false);
                return IconButton(
                  tooltip: 'Next',
                  onPressed: canSkipNext
                      ? () => _runPlaybackAction(_player.seekToNext)
                      : null,
                  style: buttonStyle,
                  icon: const Icon(Icons.skip_next, size: 23),
                );
              },
            );
          },
        ),
        StreamBuilder<LoopMode>(
          stream: _audioPlayer?.loopModeStream,
          initialData: _audioPlayer?.loopMode ?? LoopMode.off,
          builder: (context, snapshot) {
            final loopMode = snapshot.data ?? LoopMode.off;
            return IconButton(
              tooltip: switch (loopMode) {
                LoopMode.off => 'Repeat off',
                LoopMode.all => 'Repeat all',
                LoopMode.one => 'Repeat one',
              },
              onPressed: !_hasUniversalTrack
                  ? null
                  : () => _runPlaybackAction(_player.cycleLoopMode),
              style: buttonStyle,
              icon: Icon(
                loopMode == LoopMode.one ? Icons.repeat_one : Icons.repeat,
                color: loopMode == LoopMode.off ? Colors.white70 : lime,
                size: 17,
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _progressSlider() {
    if (_isSpotifySource) {
      return _spotifyProgressSlider();
    }
    return StreamBuilder<Duration>(
      stream: _audioPlayer?.positionStream,
      initialData: Duration.zero,
      builder: (context, positionSnapshot) {
        return StreamBuilder<Duration?>(
          stream: _audioPlayer?.durationStream,
          initialData: _currentTrack?.duration,
          builder: (context, durationSnapshot) {
            final duration = durationSnapshot.data ?? _currentTrack?.duration;
            final maxSeconds = duration == null || duration <= Duration.zero
                ? 1.0
                : duration.inMilliseconds / 1000;
            final position = _seekPosition ?? positionSnapshot.data!;
            final sliderMaxMilliseconds = (maxSeconds * 1000).round();
            final sliderValue = position.inMilliseconds
                .clamp(0, sliderMaxMilliseconds)
                .toDouble();
            final canSeek =
                _currentTrack != null &&
                duration != null &&
                duration > Duration.zero;

            return Row(
              children: [
                SizedBox(
                  width: 38,
                  child: Text(
                    _formatDuration(position),
                    textAlign: TextAlign.right,
                    style: const TextStyle(color: Colors.white54, fontSize: 9),
                  ),
                ),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      overlayColor: lime.withValues(alpha: 0.16),
                      trackHeight: 3,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 6,
                      ),
                    ),
                    child: Tooltip(
                      message: 'Seek playback position',
                      child: Slider(
                        value: sliderValue / 1000,
                        min: 0,
                        max: maxSeconds,
                        label:
                            '${_formatDuration(position)} / '
                            '${_formatDuration(duration)}',
                        onChangeStart: canSeek
                            ? (value) => setState(
                                () => _seekPosition = Duration(
                                  milliseconds: (value * 1000).round(),
                                ),
                              )
                            : null,
                        onChanged: canSeek
                            ? (value) => setState(
                                () => _seekPosition = Duration(
                                  milliseconds: (value * 1000).round(),
                                ),
                              )
                            : null,
                        onChangeEnd: canSeek
                            ? (value) async {
                                await _seekTo(value, duration);
                                if (mounted) {
                                  setState(() => _seekPosition = null);
                                }
                              }
                            : null,
                        activeColor: lime,
                        inactiveColor: Colors.white24,
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: 38,
                  child: Text(
                    _formatDuration(duration),
                    style: const TextStyle(color: Colors.white54, fontSize: 9),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _spotifyProgressSlider() {
    final duration = _universalDuration;
    final maxSeconds = duration == null || duration <= Duration.zero
        ? 1.0
        : duration.inMilliseconds / 1000;
    final position =
        _spotifySeekPosition ??
        Duration(milliseconds: _spotifyPlayback.progressMs);
    final value = position.inMilliseconds
        .clamp(0, (maxSeconds * 1000).round())
        .toDouble();
    final canSeek = _spotifyPlayback.canControl && duration != null;

    return Row(
      children: [
        SizedBox(
          width: 38,
          child: Text(
            _formatDuration(position),
            textAlign: TextAlign.right,
            style: const TextStyle(color: Colors.white54, fontSize: 9),
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              overlayColor: lime.withValues(alpha: 0.16),
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            ),
            child: Tooltip(
              message: 'Seek playback position',
              child: Slider(
                key: const ValueKey('universal-spotify-progress'),
                value: value / 1000,
                min: 0,
                max: maxSeconds,
                label:
                    '${_formatDuration(position)} / '
                    '${_formatDuration(duration)}',
                onChangeStart: canSeek
                    ? (seconds) => setState(
                        () => _spotifySeekPosition = Duration(
                          milliseconds: (seconds * 1000).round(),
                        ),
                      )
                    : null,
                onChanged: canSeek
                    ? (seconds) => setState(
                        () => _spotifySeekPosition = Duration(
                          milliseconds: (seconds * 1000).round(),
                        ),
                      )
                    : null,
                onChangeEnd: canSeek
                    ? (seconds) async {
                        await _spotifyPlayerBridge.onSeek?.call(
                          (seconds * 1000).round(),
                        );
                        if (mounted) {
                          setState(() => _spotifySeekPosition = null);
                        }
                      }
                    : null,
                activeColor: lime,
                inactiveColor: Colors.white24,
              ),
            ),
          ),
        ),
        SizedBox(
          width: 38,
          child: Text(
            _formatDuration(duration),
            style: const TextStyle(color: Colors.white54, fontSize: 9),
          ),
        ),
      ],
    );
  }
}

class _QuickAccessItem {
  const _QuickAccessItem({
    required this.title,
    required this.detail,
    required this.icon,
    required this.onTap,
  });

  final String title;
  final String detail;
  final IconData icon;
  final VoidCallback onTap;
}

class _AuroraGlow extends StatelessWidget {
  const _AuroraGlow({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: 440,
        height: 440,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color.withValues(alpha: 0.14), color.withValues(alpha: 0)],
          ),
        ),
      ),
    );
  }
}
