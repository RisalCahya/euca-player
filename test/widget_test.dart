// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'dart:async';
import 'dart:ui' show PointerDeviceKind;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:euca_player/main.dart';
import 'package:euca_player/models/music_playlist.dart';
import 'package:euca_player/models/track.dart';
import 'package:euca_player/services/favorite_service.dart';
import 'package:euca_player/services/dynamic_window_manager.dart';
import 'package:euca_player/services/local_music_service.dart';
import 'package:euca_player/services/playlist_service.dart';
import 'package:euca_player/services/recently_played_service.dart';
import 'package:euca_player/services/settings_service.dart';
import 'package:euca_player/services/spotify_service.dart';
import 'package:euca_player/widgets/albums_view.dart';
import 'package:euca_player/widgets/dynamic_mode_view.dart';
import 'package:euca_player/widgets/music_library_view.dart';
import 'package:euca_player/widgets/playlist_name_dialog.dart';
import 'package:euca_player/widgets/playlist_view.dart';
import 'package:euca_player/widgets/settings_view.dart';
import 'package:euca_player/widgets/spotify_controller_view.dart';

class _MemoryPlaylistService extends PlaylistService {
  List<MusicPlaylist> savedPlaylists = const [];

  @override
  Future<List<MusicPlaylist>> loadPlaylists() async => savedPlaylists;

  @override
  Future<void> savePlaylists(List<MusicPlaylist> playlists) async {
    savedPlaylists = List.unmodifiable(playlists);
  }
}

class _MemoryFavoriteService extends FavoriteService {
  Set<String> paths = {};

  @override
  Future<Set<String>> loadFavoritePaths() async => paths;

  @override
  Future<void> saveFavoritePaths(Set<String> paths) async {
    this.paths = Set.of(paths);
  }
}

class _MemoryRecentlyPlayedService extends RecentlyPlayedService {
  List<String> paths = const [];

  @override
  Future<List<String>> loadTrackPaths() async => List.of(paths);

  @override
  Future<List<String>> recordPlayedPath(String path) async {
    paths = [path, ...paths.where((savedPath) => savedPath != path)];
    return List.of(paths);
  }
}

class _MemorySettingsService extends SettingsService {
  AppSettings settings = AppSettings.defaults;
  int resetCount = 0;

  @override
  Future<AppSettings> loadSettings() async => settings;

  @override
  Future<void> saveSettings(AppSettings settings) async {
    this.settings = settings;
  }

  @override
  Future<AppSettings> resetSettings() async {
    resetCount++;
    settings = AppSettings.defaults;
    return settings;
  }
}

class _MemoryDynamicWindowManager implements DynamicWindowManager {
  bool dynamicMode = false;
  final List<Size> sizes = [];
  int dragStarts = 0;

  @override
  bool get isSupported => true;

  @override
  Future<bool> getIsDynamic() async => dynamicMode;

  @override
  Future<void> setDynamic(bool enabled) async {
    dynamicMode = enabled;
  }

  @override
  Future<void> setSize(double width, double height) async {
    sizes.add(Size(width, height));
  }

  @override
  Future<void> startDrag() async {
    dragStarts++;
  }
}

class _DeferredPlaylistService extends PlaylistService {
  final Completer<List<MusicPlaylist>> loadCompleter =
      Completer<List<MusicPlaylist>>();
  List<MusicPlaylist> savedPlaylists = const [];

  @override
  Future<List<MusicPlaylist>> loadPlaylists() => loadCompleter.future;

  @override
  Future<void> savePlaylists(List<MusicPlaylist> playlists) async {
    savedPlaylists = List.unmodifiable(playlists);
  }
}

class _MemoryLocalMusicService extends LocalMusicService {
  _MemoryLocalMusicService(this.tracks);

  final List<Track> tracks;

  @override
  Future<String?> chooseFolder({String? initialDirectory}) async =>
      'test-music-folder';

  @override
  Future<MusicScanResult> scanFolder(String folderPath) async =>
      MusicScanResult(
        tracks: tracks,
        metadataErrorCount: 0,
        failedFolderCount: 0,
      );
}

class _MemorySpotifyService extends SpotifyService {
  _MemorySpotifyService() : super(clientId: 'test-client-id');

  SpotifyAccount? account;
  int nextRequests = 0;
  int previousRequests = 0;
  int transferRequests = 0;
  int playRequests = 0;
  int pauseRequests = 0;
  int deviceRequests = 0;
  int playbackRequests = 0;
  int activePlaybackRequests = 0;
  int maxActivePlaybackRequests = 0;
  int activeSearchRequests = 0;
  int maxActiveSearchRequests = 0;
  int queueRequests = 0;
  int recentlyPlayedRequests = 0;
  int trackPlayRequests = 0;
  int deviceVolume = 35;
  bool playbackIsPlaying = true;
  int playbackProgressMs = 30000;
  String playbackDeviceId = 'active-device';
  SpotifyTrack playbackTrack = const SpotifyTrack(
    name: 'Test Track',
    artists: ['EUCA Artist'],
    albumName: 'Test Album',
    artworkUrl: null,
    durationMs: 180000,
    uri: 'spotify:track:now-playing',
  );
  String? lastPauseDeviceId;
  String? lastPlayDeviceId;
  final List<String> searchQueries = [];
  final List<String> playedTrackUris = [];
  final List<int> volumeRequests = [];
  Completer<void>? volumeRequestCompleter;
  Completer<SpotifyPlaybackState?>? nextPlaybackCompleter;
  Completer<SpotifySearchResults>? nextSearchCompleter;
  Completer<SpotifyQueue>? nextQueueCompleter;
  Completer<List<SpotifyRecentlyPlayedTrack>>? nextRecentlyPlayedCompleter;
  SpotifySearchResults searchResults = const SpotifySearchResults.empty();
  SpotifyQueue queue = const SpotifyQueue.empty();
  List<SpotifyRecentlyPlayedTrack> recentlyPlayed = const [];
  SpotifyApiException? searchError;
  SpotifyApiException? queueError;
  SpotifyApiException? recentlyPlayedError;
  SpotifyApiException? playTrackError;
  SpotifyApiException? volumeError;
  SpotifyApiException? pauseError;

  @override
  Future<SpotifyAccount?> restoreSession() async => account;

  @override
  Future<List<SpotifyDevice>> getDevices() async {
    deviceRequests++;
    return [
      SpotifyDevice(
        id: 'active-device',
        name: 'Living Room',
        type: 'Speaker',
        isActive: playbackDeviceId == 'active-device',
        isRestricted: false,
        volumePercent: deviceVolume,
      ),
      SpotifyDevice(
        id: 'other-device',
        name: 'Desktop',
        type: 'Computer',
        isActive: playbackDeviceId == 'other-device',
        isRestricted: false,
        volumePercent: 55,
      ),
    ];
  }

  @override
  Future<SpotifyPlaybackState?> getPlaybackState() async {
    playbackRequests++;
    activePlaybackRequests++;
    if (activePlaybackRequests > maxActivePlaybackRequests) {
      maxActivePlaybackRequests = activePlaybackRequests;
    }
    try {
      final completer = nextPlaybackCompleter;
      nextPlaybackCompleter = null;
      return completer == null
          ? playbackSnapshot(
              isPlaying: playbackIsPlaying,
              deviceId: playbackDeviceId,
            )
          : await completer.future;
    } finally {
      activePlaybackRequests--;
    }
  }

  SpotifyPlaybackState playbackSnapshot({
    required bool isPlaying,
    String deviceId = 'active-device',
  }) => SpotifyPlaybackState(
    isPlaying: isPlaying,
    progressMs: playbackProgressMs,
    track: playbackTrack,
    device: SpotifyDevice(
      id: deviceId,
      name: deviceId == 'active-device' ? 'Living Room' : 'Desktop',
      type: deviceId == 'active-device' ? 'Speaker' : 'Computer',
      isActive: true,
      isRestricted: false,
      volumePercent: deviceId == 'active-device' ? deviceVolume : 55,
    ),
    fetchedAt: DateTime.now(),
  );

  @override
  Future<SpotifyAccount> connect() async {
    account = const SpotifyAccount(
      id: 'spotify-user',
      displayName: 'Spotify User',
      isPremium: true,
    );
    return account!;
  }

  @override
  Future<void> disconnect() async {
    account = null;
  }

  @override
  Future<void> play({String? deviceId}) async {
    playRequests++;
    lastPlayDeviceId = deviceId;
    playbackIsPlaying = true;
  }

  @override
  Future<void> pause({String? deviceId}) async {
    pauseRequests++;
    lastPauseDeviceId = deviceId;
    if (pauseError != null) {
      throw pauseError!;
    }
    playbackIsPlaying = false;
  }

  @override
  Future<SpotifySearchResults> search(String query, {int limit = 10}) async {
    searchQueries.add(query);
    activeSearchRequests++;
    if (activeSearchRequests > maxActiveSearchRequests) {
      maxActiveSearchRequests = activeSearchRequests;
    }
    try {
      if (searchError != null) {
        throw searchError!;
      }
      final completer = nextSearchCompleter;
      nextSearchCompleter = null;
      return completer == null ? searchResults : await completer.future;
    } finally {
      activeSearchRequests--;
    }
  }

  @override
  Future<SpotifyQueue> getQueue() async {
    queueRequests++;
    if (queueError != null) {
      throw queueError!;
    }
    final completer = nextQueueCompleter;
    nextQueueCompleter = null;
    return completer == null ? queue : await completer.future;
  }

  @override
  Future<List<SpotifyRecentlyPlayedTrack>> getRecentlyPlayed({
    int limit = 20,
  }) async {
    recentlyPlayedRequests++;
    if (recentlyPlayedError != null) {
      throw recentlyPlayedError!;
    }
    final completer = nextRecentlyPlayedCompleter;
    nextRecentlyPlayedCompleter = null;
    return completer == null ? recentlyPlayed : await completer.future;
  }

  @override
  Future<void> playTrack(String trackUri, {String? deviceId}) async {
    trackPlayRequests++;
    playedTrackUris.add(trackUri);
    lastPlayDeviceId = deviceId;
    if (playTrackError != null) {
      throw playTrackError!;
    }
    playbackIsPlaying = true;
  }

  @override
  Future<void> skipToNext({String? deviceId}) async {
    nextRequests++;
  }

  @override
  Future<void> skipToPrevious({String? deviceId}) async {
    previousRequests++;
  }

  @override
  Future<void> transferPlayback(String deviceId, {bool play = false}) async {
    transferRequests++;
  }

  @override
  Future<void> setVolume(int volumePercent, {String? deviceId}) async {
    volumeRequests.add(volumePercent);
    await volumeRequestCompleter?.future;
    if (volumeError case final error?) {
      throw error;
    }
    deviceVolume = volumePercent;
  }
}

Future<void> _pumpSpotifyHome(
  WidgetTester tester,
  SpotifyService spotifyService,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: EucaHome(
        playlistService: _MemoryPlaylistService(),
        favoriteService: _MemoryFavoriteService(),
        recentlyPlayedService: _MemoryRecentlyPlayedService(),
        settingsService: _MemorySettingsService(),
        spotifyService: spotifyService,
      ),
    ),
  );
  await tester.pumpAndSettle();
  final spotifyNavigation = find.byKey(const ValueKey('navigation-Spotify'));
  await tester.ensureVisible(spotifyNavigation);
  await tester.tap(spotifyNavigation);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('shows the listening dashboard and an idle player', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const EucaPlayerApp());

    expect(find.text('Choose folder'), findsOneWidget);
    expect(find.text('Good to have you here.'), findsOneWidget);
    expect(find.text('Quick access'), findsOneWidget);
    expect(find.text('Nothing playing'), findsOneWidget);
    expect(find.text('00:00'), findsOneWidget);
    expect(find.text('--:--'), findsOneWidget);
    expect(find.byTooltip('Mute'), findsOneWidget);
    expect(find.byTooltip('Volume'), findsOneWidget);
    expect(find.byTooltip('Seek playback position'), findsOneWidget);
    expect(find.byTooltip('Shuffle off'), findsOneWidget);
    expect(find.byTooltip('Repeat off'), findsOneWidget);
    expect(find.byTooltip('No track playing'), findsOneWidget);
  });

  testWidgets('mini player playback controls share a vertical center', (
    WidgetTester tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;

    for (final size in [const Size(480, 640), const Size(1280, 800)]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        MaterialApp(
          home: EucaHome(
            playlistService: _MemoryPlaylistService(),
            favoriteService: _MemoryFavoriteService(),
            recentlyPlayedService: _MemoryRecentlyPlayedService(),
            settingsService: _MemorySettingsService(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final controls = [
        find.byTooltip('Shuffle off'),
        find.byTooltip('Previous'),
        find.byTooltip('Play'),
        find.byTooltip('Next'),
        find.byTooltip('Repeat off'),
      ];
      final playRect = tester.getRect(controls[2]);
      expect(playRect.width, 48);
      expect(playRect.height, 48);
      for (final control in controls) {
        expect(
          tester.getRect(control).center.dy,
          closeTo(playRect.center.dy, 0.1),
        );
      }

      expect(
        tester.getRect(find.byTooltip('Seek playback position')).center.dy,
        greaterThan(playRect.center.dy),
      );
      if (size.width >= 620) {
        expect(
          playRect.top -
              tester
                  .getRect(find.byKey(const ValueKey('universal-player-wide')))
                  .top,
          greaterThan(4),
        );
      }
    }
  });

  testWidgets('Dynamic Mode keeps the Spotify page and routes playback', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final windowManager = _MemoryDynamicWindowManager();
    final spotifyService = _MemorySpotifyService()
      ..account = const SpotifyAccount(
        id: 'spotify-user',
        displayName: 'Spotify User',
        isPremium: true,
      );
    await tester.pumpWidget(
      MaterialApp(
        home: EucaHome(
          playlistService: _MemoryPlaylistService(),
          favoriteService: _MemoryFavoriteService(),
          recentlyPlayedService: _MemoryRecentlyPlayedService(),
          settingsService: _MemorySettingsService(),
          spotifyService: spotifyService,
          dynamicWindowManager: windowManager,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('navigation-Spotify')));
    await tester.pumpAndSettle();
    expect(find.text('Connected to Spotify'), findsOneWidget);
    expect(spotifyService.playbackRequests, greaterThan(0));
    expect(find.text('Test Track'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('dynamic-mode-entry')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const ValueKey('dynamic-mode-pill')), findsOneWidget);
    expect(find.text('Test Track'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('dynamic-mode-pill'))),
      const Size(230, 56),
    );
    expect(
      find.byKey(const ValueKey('dynamic-audio-indicator')),
      findsOneWidget,
    );

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    final pillCenter = tester.getCenter(
      find.byKey(const ValueKey('dynamic-mode-pill')),
    );
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(pillCenter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const ValueKey('dynamic-previous')), findsOneWidget);
    expect(find.byKey(const ValueKey('dynamic-play-pause')), findsOneWidget);
    expect(find.byKey(const ValueKey('dynamic-next')), findsOneWidget);
    expect(find.textContaining('SPOTIFY CONNECT'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('dynamic-mode-pill'))),
      const Size(330, 86),
    );
    expect(
      find.byKey(const ValueKey('universal-spotify-progress')),
      findsOneWidget,
    );
    expect(windowManager.sizes, isNotEmpty);

    await tester.tap(find.byKey(const ValueKey('dynamic-play-pause')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(spotifyService.pauseRequests, 1);
    await tester.tap(find.byKey(const ValueKey('dynamic-next')));
    await tester.pump();
    expect(spotifyService.nextRequests, 1);
    await tester.tap(find.byKey(const ValueKey('dynamic-previous')));
    await tester.pump();
    expect(spotifyService.previousRequests, 1);

    final playButton = tester.getCenter(
      find.byKey(const ValueKey('dynamic-play-pause')),
    );
    await mouse.moveTo(playButton);
    await mouse.down(playButton);
    await mouse.up();
    expect(windowManager.dragStarts, 0);

    final dragArea = tester.getCenter(
      find.byKey(const ValueKey('dynamic-drag-area')),
    );
    await mouse.moveTo(dragArea);
    await mouse.down(dragArea);
    await mouse.moveBy(const Offset(24, 16));
    await mouse.up();
    await tester.pump();
    expect(windowManager.dragStarts, 1);

    await mouse.moveTo(const Offset(1200, 750));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const ValueKey('dynamic-previous')), findsNothing);
    expect(
      tester.getSize(find.byKey(const ValueKey('dynamic-mode-pill'))),
      const Size(230, 56),
    );
    await mouse.moveTo(pillCenter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    await tester.tap(find.byTooltip('Return to Normal Mode'));
    await tester.pumpAndSettle();
    expect(windowManager.dynamicMode, isFalse);
    expect(find.byKey(const ValueKey('dynamic-mode-pill')), findsNothing);
    expect(find.text('Connected to Spotify'), findsOneWidget);
    expect(find.byKey(const ValueKey('navigation-Spotify')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Dynamic Mode stays synchronized with active Spotify playback', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final windowManager = _MemoryDynamicWindowManager();
    final spotifyService = _MemorySpotifyService()
      ..account = const SpotifyAccount(
        id: 'spotify-user',
        displayName: 'Spotify User',
        isPremium: true,
      );
    addTearDown(spotifyService.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: EucaHome(
          playlistService: _MemoryPlaylistService(),
          favoriteService: _MemoryFavoriteService(),
          recentlyPlayedService: _MemoryRecentlyPlayedService(),
          settingsService: _MemorySettingsService(),
          spotifyService: spotifyService,
          dynamicWindowManager: windowManager,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('navigation-Spotify')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dynamic-mode-entry')));
    await tester.pump(const Duration(milliseconds: 250));

    spotifyService
      ..playbackTrack = const SpotifyTrack(
        name: 'Updated Track',
        artists: ['Updated Artist'],
        albumName: 'Updated Album',
        artworkUrl: 'https://example.test/updated-artwork.png',
        durationMs: 240000,
        uri: 'spotify:track:updated',
      )
      ..playbackIsPlaying = false
      ..playbackProgressMs = 60000
      ..deviceVolume = 64;

    final requestsBeforeUpdate = spotifyService.playbackRequests;
    await tester.pump(const Duration(seconds: 15));
    await tester.pump();

    expect(spotifyService.playbackRequests, greaterThan(requestsBeforeUpdate));
    expect(windowManager.dynamicMode, isTrue);
    expect(find.byKey(const ValueKey('dynamic-mode-pill')), findsOneWidget);
    expect(find.text('Updated Track'), findsOneWidget);
    expect(find.text('Updated Artist'), findsOneWidget);
    expect(find.byKey(const ValueKey('dynamic-audio-indicator')), findsNothing);

    final dynamicPill = find.byKey(const ValueKey('dynamic-mode-pill'));
    final artwork = tester.widget<Image>(
      find.descendant(of: dynamicPill, matching: find.byType(Image)),
    );
    expect(
      (artwork.image as NetworkImage).url,
      'https://example.test/updated-artwork.png',
    );

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(1200, 750));
    await mouse.moveTo(tester.getCenter(dynamicPill));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byTooltip('Play'), findsOneWidget);
    expect(find.textContaining('SPOTIFY CONNECT'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('dynamic-volume-button')));
    await tester.pump(const Duration(milliseconds: 180));
    expect(
      tester.widget<Slider>(find.byKey(const ValueKey('dynamic-volume'))).value,
      closeTo(0.64, 0.01),
    );
    expect(
      tester
          .widget<Slider>(
            find.byKey(const ValueKey('universal-spotify-progress')),
          )
          .value,
      closeTo(60, 0.5),
    );

    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    expect(find.byTooltip('Pause'), findsOneWidget);
    expect(windowManager.dynamicMode, isTrue);
  });

  testWidgets(
    'Dynamic Mode reacts when Universal Player metadata and source change',
    (tester) async {
      Widget buildPlayer({
        required String title,
        required String artist,
        required String source,
        required bool isPlaying,
        required double volume,
        required double progress,
        required Key artworkKey,
      }) {
        return MaterialApp(
          home: Material(
            child: DynamicModeView(
              trackTitle: title,
              artist: artist,
              source: source,
              isPlaying: isPlaying,
              artwork: SizedBox(key: artworkKey),
              progressControl: Slider(
                key: const ValueKey('dynamic-test-progress'),
                min: 0,
                max: 240,
                value: progress,
                onChanged: (_) {},
              ),
              volume: volume,
              onVolumeChanged: (_) {},
              onPrevious: () {},
              onPlayPause: () {},
              onNext: () {},
              onRestore: () {},
              onResize: (_, _) async {},
              onDragStart: () async {},
            ),
          ),
        );
      }

      await tester.pumpWidget(
        buildPlayer(
          title: 'Local One',
          artist: 'Local Artist',
          source: 'LOCAL MUSIC',
          isPlaying: false,
          volume: 0.35,
          progress: 20,
          artworkKey: const ValueKey('local-artwork'),
        ),
      );
      expect(find.text('Local One'), findsOneWidget);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(700, 500));
      await mouse.moveTo(
        tester.getCenter(find.byKey(const ValueKey('dynamic-mode-pill'))),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.textContaining('LOCAL MUSIC'), findsOneWidget);
      expect(find.byTooltip('Play'), findsOneWidget);

      await tester.pumpWidget(
        buildPlayer(
          title: 'Spotify Two',
          artist: 'Spotify Artist',
          source: 'SPOTIFY CONNECT',
          isPlaying: true,
          volume: 0.78,
          progress: 90,
          artworkKey: const ValueKey('spotify-artwork'),
        ),
      );

      expect(find.text('Local One'), findsNothing);
      expect(find.text('Spotify Two'), findsOneWidget);
      expect(find.textContaining('SPOTIFY CONNECT'), findsOneWidget);
      expect(find.byKey(const ValueKey('local-artwork')), findsNothing);
      expect(find.byKey(const ValueKey('spotify-artwork')), findsOneWidget);
      expect(find.byTooltip('Pause'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('dynamic-volume-button')));
      await tester.pump(const Duration(milliseconds: 180));
      expect(
        tester
            .widget<Slider>(find.byKey(const ValueKey('dynamic-volume')))
            .value,
        closeTo(0.78, 0.01),
      );
      expect(
        tester
            .widget<Slider>(find.byKey(const ValueKey('dynamic-test-progress')))
            .value,
        90,
      );
      expect(find.byKey(const ValueKey('dynamic-mode-pill')), findsOneWidget);
    },
  );

  testWidgets(
    'Dynamic Mode coalesces resizes and keeps the latest hover size',
    (tester) async {
      final sizes = <Size>[];
      final firstResize = Completer<void>();
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: DynamicModeView(
              trackTitle: 'Track',
              artist: 'Artist',
              source: 'LOCAL MUSIC',
              isPlaying: false,
              artwork: const SizedBox(),
              progressControl: const SizedBox(),
              volume: 0.5,
              onVolumeChanged: null,
              onPrevious: null,
              onPlayPause: null,
              onNext: null,
              onRestore: () {},
              onResize: (width, height) {
                sizes.add(Size(width, height));
                return sizes.length == 1 ? firstResize.future : Future.value();
              },
              onDragStart: () async {},
            ),
          ),
        ),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      const outside = Offset(700, 500);
      final pill = find.byKey(const ValueKey('dynamic-mode-pill'));
      expect(tester.getTopLeft(pill), Offset.zero);
      await mouse.addPointer(location: outside);
      await mouse.moveTo(tester.getCenter(pill));
      await tester.pump();
      // The window grows once, before the pill expands, and not per frame.
      expect(sizes, [const Size(330, 86)]);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(sizes, hasLength(1));
      expect(tester.getTopLeft(pill), Offset.zero);

      // Collapsing while the first resize is still pending keeps the pill
      // anchored and sends the compact size only after the pill has shrunk.
      await mouse.moveTo(outside);
      await tester.pump();
      for (var i = 0; i < 16; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(sizes, hasLength(1));
      firstResize.complete();
      await tester.pump();
      expect(sizes.last, const Size(230, 56));
      expect(tester.getSize(pill), const Size(230, 56));

      await mouse.moveTo(tester.getCenter(pill));
      await tester.pump();
      for (var i = 0; i < 18; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(sizes, [
        const Size(330, 86),
        const Size(230, 56),
        const Size(330, 86),
      ]);
      expect(tester.getSize(pill), const Size(330, 86));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Dynamic Mode fits the actual compact and expanded windows', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(230, 56);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final windowManager = _MemoryDynamicWindowManager();
    await tester.pumpWidget(
      MaterialApp(
        home: EucaHome(
          initialDynamicMode: true,
          dynamicWindowManager: windowManager,
          playlistService: _MemoryPlaylistService(),
          favoriteService: _MemoryFavoriteService(),
          recentlyPlayedService: _MemoryRecentlyPlayedService(),
          settingsService: _MemorySettingsService(),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Nothing playing'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('dynamic-mode-pill'))),
      const Size(230, 56),
    );

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(const Offset(115, 28));
    await tester.pump();
    tester.view.physicalSize = const Size(330, 86);
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('dynamic-mode-restore')), findsOneWidget);
    expect(find.byKey(const ValueKey('dynamic-play-pause')), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('dynamic-mode-pill'))),
      const Size(330, 86),
    );

    await mouse.removePointer();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    tester.view.physicalSize = const Size(230, 56);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('dynamic-play-pause')), findsNothing);
  });

  testWidgets('opens Music Library from the sidebar', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const EucaPlayerApp());
    await tester.tap(find.byKey(const ValueKey('navigation-Your Library')));
    await tester.pumpAndSettle();

    expect(find.text('Music Library'), findsOneWidget);
    expect(
      find.text('Choose a folder to add music to your library.'),
      findsOneWidget,
    );
  });

  testWidgets('sidebar collections navigate and show their active state', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final tracks = [
      const Track(
        path: r'music\first.mp3',
        title: 'First track',
        artist: 'Same artist',
        album: 'Shared album',
      ),
      const Track(
        path: r'music\second.mp3',
        title: 'Second track',
        artist: 'Same artist',
        album: 'Shared album',
      ),
      const Track(
        path: r'music\third.mp3',
        title: 'Third track',
        artist: 'Another artist',
        album: 'Other album',
      ),
    ];
    final favoriteService = _MemoryFavoriteService()..paths = {tracks[1].path};
    final recentService = _MemoryRecentlyPlayedService()
      ..paths = [tracks[2].path, tracks[1].path];

    await tester.pumpWidget(
      MaterialApp(
        home: EucaHome(
          localMusicService: _MemoryLocalMusicService(tracks),
          favoriteService: favoriteService,
          recentlyPlayedService: recentService,
          settingsService: _MemorySettingsService(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsWidgets);

    await tester.tap(find.text('Choose folder'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('navigation-Liked Songs')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('liked-songs-library')),
        matching: find.text('Second track'),
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<Semantics>(
            find.byKey(const ValueKey('navigation-Liked Songs')),
          )
          .properties
          .selected,
      isTrue,
    );

    await tester.tap(find.byKey(const ValueKey('navigation-Recently Played')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('recently-played-library')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<Semantics>(
            find.byKey(const ValueKey('navigation-Recently Played')),
          )
          .properties
          .selected,
      isTrue,
    );
    expect(
      tester
          .getTopLeft(
            find.descendant(
              of: find.byKey(const ValueKey('recently-played-library')),
              matching: find.text('Third track'),
            ),
          )
          .dy,
      lessThan(
        tester
            .getTopLeft(
              find.descendant(
                of: find.byKey(const ValueKey('recently-played-library')),
                matching: find.text('Second track'),
              ),
            )
            .dy,
      ),
    );

    await tester.tap(find.byKey(const ValueKey('navigation-Albums')));
    await tester.pumpAndSettle();
    expect(find.text('2 albums'), findsOneWidget);
    expect(find.text('Shared album'), findsOneWidget);
    expect(find.text('Other album'), findsOneWidget);
    expect(
      tester
          .widget<Semantics>(find.byKey(const ValueKey('navigation-Albums')))
          .properties
          .selected,
      isTrue,
    );

    await tester.tap(find.byKey(const ValueKey('navigation-Search')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('search-library')), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Third track');
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('search-library')),
        matching: find.byWidgetPredicate(
          (widget) => widget is Text && widget.data == 'Third track',
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('search-library')),
        matching: find.byWidgetPredicate(
          (widget) => widget is Text && widget.data == 'First track',
        ),
      ),
      findsNothing,
    );
    expect(
      tester
          .widget<Semantics>(find.byKey(const ValueKey('navigation-Search')))
          .properties
          .selected,
      isTrue,
    );

    await tester.tap(find.byKey(const ValueKey('navigation-Settings')));
    await tester.pumpAndSettle();
    expect(find.text('test-music-folder'), findsOneWidget);
    expect(find.byKey(const ValueKey('navigation-Settings')), findsOneWidget);
  });

  testWidgets('album tracks can be played through the supplied callback', (
    WidgetTester tester,
  ) async {
    const track = Track(
      path: 'music/album-track.mp3',
      title: 'Album track',
      artist: 'Album artist',
      album: 'Album title',
    );
    Track? selectedTrack;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AlbumsView(
            tracks: const [track],
            onTrackSelected: (value) => selectedTrack = value,
            onAddTrackToPlaylist: (_) {},
          ),
        ),
      ),
    );

    await tester.tap(find.text('Album title'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Album track'));
    expect(selectedTrack, track);
  });

  testWidgets('Home renders large track lists lazily while scrolling', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final tracks = List.generate(
      300,
      (index) => Track(
        path: 'music/$index.mp3',
        title: 'Large Track ${index.toString().padLeft(3, '0')}',
        artist: 'Artist',
        album: 'Album',
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: EucaHome(
          localMusicService: _MemoryLocalMusicService(tracks),
          playlistService: _MemoryPlaylistService(),
          favoriteService: _MemoryFavoriteService(),
          settingsService: _MemorySettingsService(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose folder'));
    await tester.pumpAndSettle();

    expect(find.text('Large Track 000'), findsOneWidget);
    expect(find.text('Large Track 299'), findsNothing);

    await tester.scrollUntilVisible(
      find.text('Large Track 299'),
      500,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView).first,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Large Track 299'), findsOneWidget);
  });

  testWidgets('opens Settings and confirms reset without clearing playlists', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final settingsService = _MemorySettingsService()
      ..settings = const AppSettings(defaultVolume: 0.55);
    final favoriteService = _MemoryFavoriteService()..paths = {'song.mp3'};
    final playlistService = _MemoryPlaylistService()
      ..savedPlaylists = const [
        MusicPlaylist(id: 'playlist-1', name: 'Keep me', tracks: []),
      ];

    await tester.pumpWidget(
      MaterialApp(
        home: EucaHome(
          playlistService: playlistService,
          favoriteService: favoriteService,
          settingsService: settingsService,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings').first);
    await tester.pumpAndSettle();

    expect(find.text('Music Library'), findsOneWidget);
    expect(find.text('No music folder selected'), findsOneWidget);
    expect(find.text('Playback'), findsOneWidget);
    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('Dark Aurora'), findsOneWidget);
    expect(find.text('EUCA Player'), findsWidgets);
    expect(find.text('1.0.0+1'), findsOneWidget);

    await tester.tap(find.text('Reset settings'));
    await tester.pumpAndSettle();
    expect(find.text('Reset settings?'), findsOneWidget);
    expect(
      find.text(
        'This clears the saved music folder and playback defaults. '
        'Playlists and favorites will be kept.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(settingsService.resetCount, 0);

    await tester.tap(find.text('Reset settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(settingsService.resetCount, 1);
    expect(settingsService.settings, AppSettings.defaults);
    expect(playlistService.savedPlaylists.single.name, 'Keep me');
    expect(favoriteService.paths, {'song.mp3'});
    expect(find.text('No music folder selected'), findsOneWidget);
  });

  testWidgets('Settings folder actions use the selected path', (
    WidgetTester tester,
  ) async {
    var chooseCount = 0;
    var rescanCount = 0;
    double? savedVolume;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SettingsView(
            musicFolderPath: r'C:\Music',
            defaultVolume: 0.7,
            isLoading: false,
            isScanning: false,
            onChooseFolder: () async {
              chooseCount++;
            },
            onRescanLibrary: () async {
              rescanCount++;
            },
            onDefaultVolumeChanged: (value) async {
              savedVolume = value;
              return true;
            },
            onResetSettings: () async {},
          ),
        ),
      ),
    );

    expect(find.text('C:\\Music'), findsOneWidget);
    await tester.tap(find.text('Choose folder'));
    await tester.tap(find.text('Rescan'));
    await tester.pumpAndSettle();
    expect(chooseCount, 1);
    expect(rescanCount, 1);

    final settingsSlider = find.descendant(
      of: find.byType(SettingsView),
      matching: find.byType(Slider),
    );
    await tester.drag(settingsSlider, const Offset(30, 0));
    await tester.pumpAndSettle();
    expect(savedVolume, isNotNull);
    expect(savedVolume, isNot(0.7));
  });

  testWidgets('searches and sorts the library tracks', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final tracks = [
      const Track(
        path: 'beta.mp3',
        title: 'Beta',
        artist: 'Alpha Artist',
        album: 'Jazz Album',
      ),
      const Track(
        path: 'alpha.mp3',
        title: 'Alpha',
        artist: 'Zulu Artist',
        album: 'Ambient Album',
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MusicLibraryView(
            tracks: tracks,
            onTrackSelected: (_) {},
            onAddTrackToPlaylist: (_) {},
          ),
        ),
      ),
    );

    expect(
      tester.getTopLeft(find.text('Alpha')).dy,
      lessThan(tester.getTopLeft(find.text('Beta')).dy),
    );

    await tester.tap(find.byTooltip('Sort library'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sort by Artist'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Beta')).dy,
      lessThan(tester.getTopLeft(find.text('Alpha')).dy),
    );

    await tester.enterText(find.byType(TextField), 'Ambient Album');
    await tester.pumpAndSettle();
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Beta'), findsNothing);
  });

  testWidgets('large Music Library stays lazy and searchable', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final tracks = List.generate(
      250,
      (index) => Track(
        path: 'music/$index.mp3',
        title: 'Library Track ${index.toString().padLeft(3, '0')}',
        artist: index.isEven ? 'Even Artist' : 'Odd Artist',
        album: 'Collection',
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MusicLibraryView(
            tracks: tracks,
            onTrackSelected: (_) {},
            onAddTrackToPlaylist: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('250 tracks'), findsOneWidget);
    expect(find.text('Library Track 249'), findsNothing);
    await tester.enterText(find.byType(TextField), 'Library Track 249');
    await tester.pumpAndSettle();
    expect(find.text('1 track'), findsOneWidget);
    expect(find.text('Library Track 249'), findsWidgets);
  });

  testWidgets('library album artwork uses a bounded decode size', (
    WidgetTester tester,
  ) async {
    final artwork = Uint8List.fromList([0, 1, 2, 3]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MusicLibraryView(
            tracks: [
              Track(
                path: 'artwork.mp3',
                title: 'Artwork Track',
                artist: 'Artist',
                album: 'Album',
                artwork: artwork,
              ),
            ],
            onTrackSelected: (_) {},
            onAddTrackToPlaylist: (_) {},
          ),
        ),
      ),
    );

    final imageProvider =
        tester.widget<Image>(find.byType(Image).first).image as ResizeImage;
    expect(imageProvider.width, 96);
    expect(imageProvider.height, 96);
  });

  testWidgets('plays and removes songs from an opened playlist', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const track = Track(
      path: 'song.mp3',
      title: 'Playlist Song',
      artist: 'Local Artist',
      album: 'Local Album',
    );
    const playlist = MusicPlaylist(
      id: 'playlist-1',
      name: 'Favorites',
      tracks: [track],
    );
    var playedTrack = false;
    var removedTrack = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlaylistView(
            playlists: const [playlist],
            activePlaylistId: playlist.id,
            onCreatePlaylist: () {},
            onOpenPlaylist: (_) {},
            onBack: () {},
            onRenamePlaylist: (_) {},
            onDeletePlaylist: (_) {},
            onPlayPlaylist: (_) {},
            onPlayTrack: (selectedPlaylist, selectedTrack) {
              playedTrack =
                  selectedPlaylist.id == playlist.id &&
                  selectedTrack.path == track.path;
            },
            onAddSongs: (_) {},
            onRemoveTrack: (selectedPlaylist, selectedTrack) {
              removedTrack =
                  selectedPlaylist.id == playlist.id &&
                  selectedTrack.path == track.path;
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Playlist Song'));
    expect(playedTrack, isTrue);
    await tester.tap(find.byTooltip('Remove from playlist'));
    expect(removedTrack, isTrue);
  });

  testWidgets('creates a playlist with Enter and persists it', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final playlistService = _MemoryPlaylistService();
    final favoriteService = _MemoryFavoriteService();

    await tester.pumpWidget(
      MaterialApp(
        home: EucaHome(
          playlistService: playlistService,
          favoriteService: favoriteService,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Create Playlist'));
    await tester.pumpAndSettle();

    final dialogField = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(dialogField, 'Created with Enter');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Created with Enter'), findsWidgets);
    await tester.tap(find.text('Create Playlist'));
    await tester.pumpAndSettle();
    await tester.enterText(dialogField, 'Created with Save');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      playlistService.savedPlaylists.map((playlist) => playlist.name),
      containsAll(['Created with Enter', 'Created with Save']),
    );
    expect(
      tester
          .widget<Semantics>(find.byKey(const ValueKey('navigation-Playlists')))
          .properties
          .selected,
      isTrue,
    );
  });

  testWidgets('waits for playlist hydration before creating a playlist', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final playlistService = _DeferredPlaylistService();
    const restoredPlaylist = MusicPlaylist(
      id: 'restored',
      name: 'Restored playlist',
      tracks: [],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: EucaHome(
          playlistService: playlistService,
          favoriteService: _MemoryFavoriteService(),
          settingsService: _MemorySettingsService(),
        ),
      ),
    );

    await tester.tap(find.text('Playlists').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('New playlist'));
    await tester.pump();
    expect(find.byType(AlertDialog), findsNothing);

    playlistService.loadCompleter.complete(const [restoredPlaylist]);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);

    final dialogField = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(dialogField, 'Created after hydration');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(
      playlistService.savedPlaylists.map((playlist) => playlist.name),
      containsAll(['Restored playlist', 'Created after hydration']),
    );
  });

  testWidgets('playlist name dialog submits through Enter', (
    WidgetTester tester,
  ) async {
    String? submittedName;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                submittedName = await showDialog<String>(
                  context: context,
                  builder: (context) =>
                      const PlaylistNameDialog(title: 'Create playlist'),
                );
              },
              child: const Text('Open playlist dialog'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open playlist dialog'));
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Enter a playlist name.'), findsOneWidget);
    expect(submittedName, isNull);

    await tester.enterText(find.byType(TextField), 'From keyboard');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(submittedName, 'From keyboard');
  });

  testWidgets('Spotify Connect opens the page and connects the account', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final spotifyService = _MemorySpotifyService();
    await tester.pumpWidget(
      MaterialApp(
        home: EucaHome(
          playlistService: _MemoryPlaylistService(),
          favoriteService: _MemoryFavoriteService(),
          recentlyPlayedService: _MemoryRecentlyPlayedService(),
          settingsService: _MemorySettingsService(),
          spotifyService: spotifyService,
        ),
      ),
    );

    await tester.tap(find.text('Spotify Connect'));
    await tester.pumpAndSettle();
    expect(find.text('Spotify is not connected'), findsOneWidget);

    await tester.tap(find.text('Connect Spotify'));
    await tester.pumpAndSettle();
    expect(find.text('Connected to Spotify'), findsOneWidget);
    expect(find.textContaining('Spotify User'), findsOneWidget);

    final devicesBeforeReturn = spotifyService.deviceRequests;
    final playbackBeforeReturn = spotifyService.playbackRequests;
    await tester.tap(find.byKey(const ValueKey('navigation-Settings')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('navigation-Spotify')));
    await tester.pumpAndSettle();
    expect(spotifyService.deviceRequests, greaterThan(devicesBeforeReturn));
    expect(spotifyService.playbackRequests, greaterThan(playbackBeforeReturn));

    expect(find.text('Test Track'), findsWidgets);
    expect(find.text('Living Room'), findsWidgets);
    expect(
      find.byKey(const ValueKey('universal-spotify-play-pause')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('spotify-play')), findsNothing);
    expect(find.byKey(const ValueKey('spotify-seek')), findsNothing);

    await tester.ensureVisible(
      find.byKey(const ValueKey('universal-spotify-next')),
    );
    await tester.tap(find.byKey(const ValueKey('universal-spotify-next')));
    await tester.pumpAndSettle();
    expect(spotifyService.nextRequests, 1);

    await tester.ensureVisible(
      find.byKey(const ValueKey('universal-spotify-previous')),
    );
    await tester.tap(find.byKey(const ValueKey('universal-spotify-previous')));
    await tester.pumpAndSettle();
    expect(spotifyService.previousRequests, 1);

    await tester.ensureVisible(
      find.byKey(const ValueKey('spotify-transfer-other-device')),
    );
    await tester.tap(
      find.byKey(const ValueKey('spotify-transfer-other-device')),
    );
    await tester.pumpAndSettle();
    expect(spotifyService.transferRequests, 1);

    await tester.tap(find.byKey(const ValueKey('spotify-disconnect')));
    await tester.pumpAndSettle();
    expect(find.text('Spotify is not connected'), findsOneWidget);
  });

  testWidgets('Spotify controller explains the Premium requirement', (
    WidgetTester tester,
  ) async {
    final spotifyService = _MemorySpotifyService()
      ..account = const SpotifyAccount(
        id: 'spotify-user',
        displayName: 'Spotify User',
        isPremium: false,
      );
    addTearDown(spotifyService.dispose);

    await _pumpSpotifyHome(tester, spotifyService);

    expect(
      find.text(
        'Spotify Premium is required to use Connect playback controls.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('spotify-next')), findsNothing);
  });

  testWidgets('Spotify volume debounce sends only the latest value', (
    WidgetTester tester,
  ) async {
    final spotifyService = _MemorySpotifyService()
      ..account = const SpotifyAccount(
        id: 'spotify-user',
        displayName: 'Spotify User',
        isPremium: true,
      )
      ..volumeRequestCompleter = Completer<void>();
    addTearDown(spotifyService.dispose);

    await _pumpSpotifyHome(tester, spotifyService);

    final sliderFinder = find.byKey(const ValueKey('universal-volume'));
    var slider = tester.widget<Slider>(sliderFinder);
    slider.onChanged!(0.65);
    await tester.pump();
    expect(tester.widget<Slider>(sliderFinder).value, closeTo(0.65, 0.01));
    expect(spotifyService.volumeRequests, isEmpty);
    await tester.pump(const Duration(milliseconds: 400));
    expect(spotifyService.volumeRequests, [65]);

    slider = tester.widget<Slider>(sliderFinder);
    slider.onChanged!(0.82);
    await tester.pump();
    expect(tester.widget<Slider>(sliderFinder).value, closeTo(0.82, 0.01));
    await tester.pump(const Duration(milliseconds: 400));
    expect(spotifyService.volumeRequests, [65]);

    spotifyService.volumeRequestCompleter!.complete();
    await tester.pumpAndSettle();
    expect(spotifyService.volumeRequests, [65, 82]);
    expect(spotifyService.deviceVolume, 82);
  });

  testWidgets('Spotify volume API errors are displayed', (
    WidgetTester tester,
  ) async {
    final spotifyService = _MemorySpotifyService()
      ..account = const SpotifyAccount(
        id: 'spotify-user',
        displayName: 'Spotify User',
        isPremium: true,
      )
      ..volumeError = const SpotifyApiException(
        'Could not set Spotify volume.',
        statusCode: 500,
      );
    addTearDown(spotifyService.dispose);

    await _pumpSpotifyHome(tester, spotifyService);

    final slider = tester.widget<Slider>(
      find.byKey(const ValueKey('universal-volume')),
    );
    slider.onChanged!(0.70);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(spotifyService.volumeRequests, [70]);
    expect(find.text('Could not set Spotify volume.'), findsOneWidget);
  });

  testWidgets('Spotify polling pauses while inactive and refreshes on resume', (
    WidgetTester tester,
  ) async {
    final spotifyService = _MemorySpotifyService()
      ..account = const SpotifyAccount(
        id: 'spotify-user',
        displayName: 'Spotify User',
        isPremium: true,
      );
    addTearDown(spotifyService.dispose);

    await _pumpSpotifyHome(tester, spotifyService);

    expect(spotifyService.deviceRequests, 1);
    expect(spotifyService.playbackRequests, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 30));
    expect(spotifyService.playbackRequests, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(spotifyService.deviceRequests, 2);
    expect(spotifyService.playbackRequests, 2);
  });

  testWidgets(
    'Spotify drops stale playback responses and serializes refreshes',
    (WidgetTester tester) async {
      final spotifyService = _MemorySpotifyService()
        ..account = const SpotifyAccount(
          id: 'spotify-user',
          displayName: 'Spotify User',
          isPremium: true,
        );
      addTearDown(spotifyService.dispose);

      await _pumpSpotifyHome(tester, spotifyService);

      final stalePlayback = Completer<SpotifyPlaybackState?>();
      spotifyService.nextPlaybackCompleter = stalePlayback;
      await tester.pump(const Duration(seconds: 15));
      expect(spotifyService.playbackRequests, 2);

      await tester.ensureVisible(
        find.byKey(const ValueKey('universal-spotify-play-pause')),
      );
      await tester.tap(
        find.byKey(const ValueKey('universal-spotify-play-pause')),
      );
      await tester.pump();
      expect(spotifyService.pauseRequests, 1);
      expect(spotifyService.playbackRequests, 2);

      stalePlayback.complete(spotifyService.playbackSnapshot(isPlaying: true));
      await tester.pumpAndSettle();

      expect(spotifyService.playbackRequests, 3);
      expect(spotifyService.maxActivePlaybackRequests, 1);
      expect(
        find.byKey(const ValueKey('universal-spotify-play-pause')),
        findsOneWidget,
      );
    },
  );

  testWidgets('Spotify player progress advances while its page is inactive', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final spotifyService = _MemorySpotifyService()
      ..account = const SpotifyAccount(
        id: 'spotify-user',
        displayName: 'Spotify User',
        isPremium: true,
      );
    addTearDown(spotifyService.dispose);

    await _pumpSpotifyHome(tester, spotifyService);
    final progressFinder = find.byKey(
      const ValueKey('universal-spotify-progress'),
    );
    final initialProgress = tester.widget<Slider>(progressFinder).value;

    await tester.tap(find.byKey(const ValueKey('navigation-Settings')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));

    expect(
      tester.widget<Slider>(progressFinder).value,
      greaterThan(initialProgress),
    );
  });

  testWidgets('Spotify follows the playback device when it changes', (
    WidgetTester tester,
  ) async {
    final spotifyService = _MemorySpotifyService()
      ..account = const SpotifyAccount(
        id: 'spotify-user',
        displayName: 'Spotify User',
        isPremium: true,
      );
    addTearDown(spotifyService.dispose);

    await _pumpSpotifyHome(tester, spotifyService);

    spotifyService.playbackDeviceId = 'other-device';
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();

    expect(spotifyService.deviceRequests, 2);
    await tester.ensureVisible(
      find.byKey(const ValueKey('universal-spotify-play-pause')),
    );
    await tester.tap(
      find.byKey(const ValueKey('universal-spotify-play-pause')),
    );
    await tester.pumpAndSettle();
    expect(spotifyService.lastPauseDeviceId, 'other-device');
  });

  testWidgets('Spotify explains playback restriction errors', (
    WidgetTester tester,
  ) async {
    final spotifyService = _MemorySpotifyService()
      ..account = const SpotifyAccount(
        id: 'spotify-user',
        displayName: 'Spotify User',
        isPremium: true,
      )
      ..pauseError = const SpotifyApiException(
        'Restriction violated',
        statusCode: 403,
      );
    addTearDown(spotifyService.dispose);

    await _pumpSpotifyHome(tester, spotifyService);

    await tester.ensureVisible(
      find.byKey(const ValueKey('universal-spotify-play-pause')),
    );
    await tester.tap(
      find.byKey(const ValueKey('universal-spotify-play-pause')),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('current track or device'), findsOneWidget);
    expect(find.textContaining('Restriction violated'), findsOneWidget);
  });

  testWidgets('Spotify search debounces, groups results, and plays by URI', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final spotifyService = _MemorySpotifyService()
      ..account = const SpotifyAccount(
        id: 'spotify-user',
        displayName: 'Spotify User',
        isPremium: true,
      )
      ..searchResults = const SpotifySearchResults(
        tracks: [
          SpotifyTrack(
            id: 'track-id',
            uri: 'spotify:track:track-id',
            name: 'Search Track',
            artists: ['Track Artist'],
            albumName: 'Track Album',
            artworkUrl: null,
            durationMs: 180000,
          ),
        ],
        artists: [
          SpotifyArtist(
            id: 'artist-id',
            uri: 'spotify:artist:artist-id',
            name: 'Search Artist',
            imageUrl: null,
          ),
        ],
        albums: [
          SpotifyAlbum(
            id: 'album-id',
            uri: 'spotify:album:album-id',
            name: 'Search Album',
            artists: ['Album Artist'],
            imageUrl: null,
          ),
        ],
      );
    addTearDown(spotifyService.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SpotifyControllerView(service: spotifyService)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('spotify-section-search')));
    await tester.pumpAndSettle();

    final searchField = find.byKey(const ValueKey('spotify-search-field'));
    await tester.enterText(searchField, 'first query');
    await tester.pump(const Duration(milliseconds: 399));
    expect(spotifyService.searchQueries, isEmpty);
    expect(
      find.byKey(const ValueKey('spotify-search-loading')),
      findsOneWidget,
    );

    await tester.enterText(searchField, 'final query');
    await tester.pump(const Duration(milliseconds: 399));
    expect(spotifyService.searchQueries, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();

    expect(spotifyService.searchQueries, ['final query']);
    expect(find.text('Search Track'), findsOneWidget);
    expect(find.text('Search Artist'), findsOneWidget);
    expect(find.text('Search Album'), findsOneWidget);

    final trackTile = find.byKey(
      const ValueKey('spotify-search-track-spotify:track:track-id'),
    );
    await tester.ensureVisible(trackTile);
    await tester.tap(trackTile);
    await tester.pumpAndSettle();
    expect(spotifyService.playedTrackUris, ['spotify:track:track-id']);
    expect(spotifyService.lastPlayDeviceId, 'active-device');
  });

  testWidgets('Spotify search serializes requests and drops stale results', (
    WidgetTester tester,
  ) async {
    final spotifyService = _MemorySpotifyService()
      ..account = const SpotifyAccount(
        id: 'spotify-user',
        displayName: 'Spotify User',
        isPremium: true,
      );
    addTearDown(spotifyService.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SpotifyControllerView(service: spotifyService)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('spotify-section-search')));
    await tester.pumpAndSettle();

    final firstResponse = Completer<SpotifySearchResults>();
    spotifyService.nextSearchCompleter = firstResponse;
    final searchField = find.byKey(const ValueKey('spotify-search-field'));
    await tester.enterText(searchField, 'first');
    await tester.pump(const Duration(milliseconds: 400));
    expect(spotifyService.searchQueries, ['first']);

    await tester.enterText(searchField, 'second');
    await tester.pump(const Duration(milliseconds: 400));
    expect(spotifyService.searchQueries, ['first']);

    firstResponse.complete(
      const SpotifySearchResults(
        tracks: [
          SpotifyTrack(
            name: 'Stale Result',
            artists: [],
            albumName: 'Old Album',
            artworkUrl: null,
            durationMs: 1000,
          ),
        ],
        artists: [],
        albums: [],
      ),
    );
    await tester.pumpAndSettle();

    expect(spotifyService.searchQueries, ['first', 'second']);
    expect(spotifyService.maxActiveSearchRequests, 1);
    expect(find.text('Stale Result'), findsNothing);
  });

  testWidgets('Spotify search shows empty and API error states', (
    WidgetTester tester,
  ) async {
    final spotifyService = _MemorySpotifyService()
      ..account = const SpotifyAccount(
        id: 'spotify-user',
        displayName: 'Spotify User',
        isPremium: true,
      );
    addTearDown(spotifyService.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SpotifyControllerView(service: spotifyService)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('spotify-section-search')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('spotify-search-field')),
      'missing',
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('No Spotify results found.'), findsOneWidget);

    spotifyService.searchError = const SpotifyApiException(
      'Spotify API request failed (HTTP 429): slow down',
      statusCode: 429,
      retryAfterSeconds: 8,
    );
    await tester.enterText(
      find.byKey(const ValueKey('spotify-search-field')),
      'rate limited',
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.textContaining('Try again in 8 seconds'), findsOneWidget);
  });

  testWidgets('Spotify queue and recent tracks play on the selected device', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final spotifyService = _MemorySpotifyService()
      ..account = const SpotifyAccount(
        id: 'spotify-user',
        displayName: 'Spotify User',
        isPremium: true,
      )
      ..queue = const SpotifyQueue(
        currentlyPlaying: SpotifyTrack(
          uri: 'spotify:track:current',
          name: 'Current Queue Track',
          artists: ['Current Artist'],
          albumName: 'Current Album',
          artworkUrl: null,
          durationMs: 180000,
        ),
        tracks: [
          SpotifyTrack(
            uri: 'spotify:track:queued',
            name: 'Queued Track',
            artists: ['Queue Artist'],
            albumName: 'Queue Album',
            artworkUrl: null,
            durationMs: 190000,
          ),
        ],
      )
      ..recentlyPlayed = [
        SpotifyRecentlyPlayedTrack(
          track: const SpotifyTrack(
            uri: 'spotify:track:recent',
            name: 'Recent Track',
            artists: ['Recent Artist'],
            albumName: 'Recent Album',
            artworkUrl: null,
            durationMs: 200000,
          ),
          playedAt: DateTime.utc(2026, 1, 2, 3, 4),
        ),
      ];
    addTearDown(spotifyService.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SpotifyControllerView(service: spotifyService)),
      ),
    );
    await tester.pumpAndSettle();
    final queueCompleter = Completer<SpotifyQueue>();
    spotifyService.nextQueueCompleter = queueCompleter;
    await tester.tap(find.byKey(const ValueKey('spotify-section-queue')));
    await tester.pump();
    expect(find.byKey(const ValueKey('spotify-queue-loading')), findsOneWidget);
    queueCompleter.complete(spotifyService.queue);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('spotify-queue-current')), findsOneWidget);
    expect(find.text('Current Queue Track'), findsOneWidget);
    expect(find.text('Queued Track'), findsOneWidget);
    final queuedTrack = find.byKey(
      const ValueKey('spotify-queue-track-spotify:track:queued'),
    );
    await tester.ensureVisible(queuedTrack);
    await tester.tap(queuedTrack);
    await tester.pumpAndSettle();
    expect(spotifyService.playedTrackUris, ['spotify:track:queued']);

    await tester.tap(
      find.byKey(const ValueKey('spotify-section-recentlyPlayed')),
    );
    await tester.pumpAndSettle();
    expect(spotifyService.recentlyPlayedRequests, 1);
    expect(find.text('Recent Track'), findsOneWidget);
    expect(find.textContaining('1/2'), findsOneWidget);
    final recentTrack = find.byKey(
      const ValueKey('spotify-recent-track-spotify:track:recent'),
    );
    await tester.ensureVisible(recentTrack);
    await tester.tap(recentTrack);
    await tester.pumpAndSettle();
    expect(spotifyService.playedTrackUris, [
      'spotify:track:queued',
      'spotify:track:recent',
    ]);
  });

  testWidgets('Spotify queue and recent history show empty and error states', (
    WidgetTester tester,
  ) async {
    final spotifyService = _MemorySpotifyService()
      ..account = const SpotifyAccount(
        id: 'spotify-user',
        displayName: 'Spotify User',
        isPremium: true,
      );
    addTearDown(spotifyService.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SpotifyControllerView(service: spotifyService)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('spotify-section-queue')));
    await tester.pumpAndSettle();
    expect(find.text('The Spotify queue is empty.'), findsOneWidget);

    spotifyService.queueError = const SpotifyApiException(
      'Spotify API request failed (HTTP 403): Insufficient client scope',
      statusCode: 403,
    );
    await tester.tap(find.byKey(const ValueKey('spotify-queue-refresh')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('spotify-queue-error')), findsOneWidget);
    expect(find.textContaining('Disconnect and reconnect'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('spotify-section-recentlyPlayed')),
    );
    await tester.pumpAndSettle();
    expect(find.text('No recently played Spotify tracks.'), findsOneWidget);

    spotifyService.recentlyPlayedError = const SpotifyApiException(
      'Spotify API request failed (HTTP 429): slow down',
      statusCode: 429,
      retryAfterSeconds: 3,
    );
    await tester.tap(find.byKey(const ValueKey('spotify-recent-refresh')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('spotify-recent-error')), findsOneWidget);
    expect(find.textContaining('Try again in 3 seconds'), findsOneWidget);
  });

  testWidgets(
    'leaving Spotify Recently Played and switching modules keeps the tree stable',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final spotifyService = _MemorySpotifyService()
        ..account = const SpotifyAccount(
          id: 'spotify-user',
          displayName: 'Spotify User',
          isPremium: true,
        )
        ..recentlyPlayed = List.generate(
          20,
          (index) => SpotifyRecentlyPlayedTrack(
            track: SpotifyTrack(
              uri: 'spotify:track:recent-$index',
              name: 'Recent Track $index',
              artists: const ['EUCA Artist'],
              albumName: 'EUCA Album',
              artworkUrl: 'https://example.test/recent-$index.jpg',
              durationMs: 180000,
            ),
            playedAt: DateTime.utc(2026, 1, 2, 3, 4),
          ),
        );
      addTearDown(spotifyService.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.windows),
          home: EucaHome(
            playlistService: _MemoryPlaylistService(),
            favoriteService: _MemoryFavoriteService(),
            recentlyPlayedService: _MemoryRecentlyPlayedService(),
            settingsService: _MemorySettingsService(),
            spotifyService: spotifyService,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final pendingHistory = Completer<List<SpotifyRecentlyPlayedTrack>>();
      spotifyService.nextRecentlyPlayedCompleter = pendingHistory;
      await tester.tap(find.byKey(const ValueKey('navigation-Spotify')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      final recentlyPlayedSection = find.byKey(
        const ValueKey('spotify-section-recentlyPlayed'),
      );
      await tester.ensureVisible(recentlyPlayedSection);
      await tester.tap(recentlyPlayedSection);
      await tester.pump();
      expect(
        find.byKey(const ValueKey('spotify-recent-loading')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('navigation-Settings')));
      await tester.pumpAndSettle();
      pendingHistory.complete(spotifyService.recentlyPlayed);
      await tester.pumpAndSettle();
      expect(find.text('Settings'), findsWidgets);

      await tester.tap(find.byKey(const ValueKey('navigation-Spotify')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('spotify-section-queue')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('spotify-section-search')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('spotify-section-nowPlaying')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('spotify-section-recentlyPlayed')),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(
          const ValueKey('spotify-recent-track-spotify:track:recent-19'),
        ),
      );
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(1200, 800);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('navigation-Search')));
      await tester.pumpAndSettle();
      expect(find.text('Search'), findsWidgets);

      await tester.tap(find.byKey(const ValueKey('navigation-Your Library')));
      await tester.pumpAndSettle();
      expect(find.text('Music Library'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('navigation-Spotify')));
      await tester.pumpAndSettle();
      final finalRecentlyPlayedSection = find.byKey(
        const ValueKey('spotify-section-recentlyPlayed'),
      );
      await tester.ensureVisible(finalRecentlyPlayedSection);
      await tester.tap(finalRecentlyPlayedSection);
      await tester.pumpAndSettle();
      expect(find.text('Recently Played'), findsWidgets);
    },
  );

  testWidgets('Spotify track selection explains unavailable devices', (
    WidgetTester tester,
  ) async {
    final spotifyService = _MemorySpotifyService()
      ..account = const SpotifyAccount(
        id: 'spotify-user',
        displayName: 'Spotify User',
        isPremium: true,
      )
      ..searchResults = const SpotifySearchResults(
        tracks: [
          SpotifyTrack(
            uri: 'spotify:track:unavailable',
            name: 'Unavailable Track',
            artists: ['Artist'],
            albumName: 'Album',
            artworkUrl: null,
            durationMs: 180000,
          ),
        ],
        artists: [],
        albums: [],
      )
      ..playTrackError = const SpotifyApiException(
        'Spotify API request failed (HTTP 404): No active device',
        statusCode: 404,
      );
    addTearDown(spotifyService.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SpotifyControllerView(service: spotifyService)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('spotify-section-search')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('spotify-search-field')),
      'unavailable',
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(
        const ValueKey('spotify-search-track-spotify:track:unavailable'),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('No active Spotify playback device was found'),
      findsOneWidget,
    );
  });

  testWidgets(
    'Spotify status and devices stay responsive without duplicate controls',
    (WidgetTester tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final size in [
        const Size(320, 480),
        const Size(480, 640),
        const Size(800, 600),
      ]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        final spotifyService = _MemorySpotifyService()
          ..account = const SpotifyAccount(
            id: 'spotify-user',
            displayName: 'Spotify User',
            isPremium: true,
          );
        addTearDown(spotifyService.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SpotifyControllerView(
                key: ValueKey('spotify-${size.width}x${size.height}'),
                service: spotifyService,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('spotify-now-playing-status')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('spotify-device-refresh')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('spotify-header-account-device')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('spotify-now-playing-artwork')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('spotify-previous')), findsNothing);
        expect(find.byKey(const ValueKey('spotify-pause')), findsNothing);
        expect(find.byKey(const ValueKey('spotify-next')), findsNothing);
        expect(find.byKey(const ValueKey('spotify-volume')), findsNothing);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('Spotify Hub shows live recent tracks and quick access', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final spotifyService = _MemorySpotifyService()
      ..account = const SpotifyAccount(
        id: 'spotify-user',
        displayName: 'Spotify User',
        isPremium: true,
      )
      ..recentlyPlayed = [
        SpotifyRecentlyPlayedTrack(
          track: const SpotifyTrack(
            uri: 'spotify:track:hub-recent',
            name: 'Hub Recent Track',
            artists: ['Hub Artist'],
            albumName: 'Hub Album',
            artworkUrl: null,
            durationMs: 180000,
          ),
          playedAt: DateTime.utc(2026, 11, 23, 3, 0),
        ),
      ];
    addTearDown(spotifyService.dispose);

    await _pumpSpotifyHome(tester, spotifyService);
    expect(spotifyService.recentlyPlayedRequests, 1);
    expect(find.text('Hub Recent Track'), findsOneWidget);
    expect(find.textContaining('Hub Artist'), findsOneWidget);
    expect(
      find.byKey(
        const ValueKey('spotify-hub-recent-track-spotify:track:hub-recent'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('spotify-quick-search')), findsOneWidget);
    expect(find.byKey(const ValueKey('spotify-quick-queue')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('spotify-device-active-device-active')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('spotify-device-active-device-selected')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('spotify-quick-search')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('spotify-search-field')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('spotify-section-nowPlaying')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('spotify-quick-queue')));
    await tester.pumpAndSettle();
    expect(find.text('Spotify Queue'), findsOneWidget);
    expect(spotifyService.queueRequests, 1);
  });

  testWidgets('Spotify sidebar typography matches primary menu labels', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final spotifyService = _MemorySpotifyService();
    addTearDown(spotifyService.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: EucaHome(
          playlistService: _MemoryPlaylistService(),
          favoriteService: _MemoryFavoriteService(),
          recentlyPlayedService: _MemoryRecentlyPlayedService(),
          settingsService: _MemorySettingsService(),
          spotifyService: spotifyService,
        ),
      ),
    );

    final spotifyNavigation = find.byKey(const ValueKey('navigation-Spotify'));
    final homeNavigation = find.byKey(const ValueKey('navigation-Home'));
    Text menuLabel(Finder navigation, String label) => tester.widget<Text>(
      find.descendant(of: navigation, matching: find.text(label)),
    );
    void expectSameTypography(TextStyle? actual, TextStyle? expected) {
      expect(actual?.fontFamily, expected?.fontFamily);
      expect(actual?.fontSize, expected?.fontSize);
      expect(actual?.fontWeight, expected?.fontWeight);
      expect(actual?.fontStyle, expected?.fontStyle);
      expect(actual?.letterSpacing, expected?.letterSpacing);
    }

    final inactiveSpotify = menuLabel(spotifyNavigation, 'Spotify');
    final activeHome = menuLabel(homeNavigation, 'Home');
    final homeRect = tester.getRect(homeNavigation);
    final searchRect = tester.getRect(
      find.byKey(const ValueKey('navigation-Search')),
    );
    final settingsRect = tester.getRect(
      find.byKey(const ValueKey('navigation-Settings')),
    );
    final spotifyRect = tester.getRect(spotifyNavigation);
    expect(spotifyRect.left, homeRect.left);
    expect(spotifyRect.width, homeRect.width);
    expect(spotifyRect.height, homeRect.height);
    expect(
      spotifyRect.center.dy - settingsRect.center.dy,
      closeTo(searchRect.center.dy - homeRect.center.dy, 0.1),
    );
    expectSameTypography(inactiveSpotify.style, activeHome.style);
    expect(inactiveSpotify.style?.fontStyle, FontStyle.normal);
    expect(inactiveSpotify.textAlign, activeHome.textAlign);
    expect(inactiveSpotify.style?.color, Colors.white70);

    await tester.tap(spotifyNavigation);
    await tester.pumpAndSettle();

    final activeSpotify = menuLabel(spotifyNavigation, 'Spotify');
    final inactiveHome = menuLabel(homeNavigation, 'Home');
    expectSameTypography(activeSpotify.style, inactiveHome.style);
    expect(activeSpotify.style?.fontStyle, FontStyle.normal);
    expect(activeSpotify.textAlign, inactiveHome.textAlign);
    expect(activeSpotify.style?.color, Colors.white);
    expect(
      tester
          .widget<Icon>(
            find.descendant(of: spotifyNavigation, matching: find.byType(Icon)),
          )
          .color,
      const Color(0xFF65E6D2),
    );
    expect(
      tester.widget<Semantics>(spotifyNavigation).properties.selected,
      isTrue,
    );
  });

  testWidgets('main layout avoids overflow at narrow and normal window sizes', (
    WidgetTester tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;

    const responsiveTrack = Track(
      path: 'music/responsive.mp3',
      title: 'Responsive track',
      artist: 'EUCA artist',
      album: 'Responsive album',
    );
    final responsivePlaylist = MusicPlaylist(
      id: 'responsive-playlist',
      name: 'Responsive playlist',
      tracks: const [responsiveTrack],
    );
    final home = EucaHome(
      playlistService: _MemoryPlaylistService()
        ..savedPlaylists = [responsivePlaylist],
      favoriteService: _MemoryFavoriteService()..paths = {responsiveTrack.path},
      recentlyPlayedService: _MemoryRecentlyPlayedService(),
      settingsService: _MemorySettingsService()
        ..settings = const AppSettings(musicFolderPath: 'test-music-folder'),
      localMusicService: _MemoryLocalMusicService(const [responsiveTrack]),
      spotifyService: _MemorySpotifyService(),
    );

    for (final size in [
      const Size(320, 480),
      const Size(480, 640),
      const Size(800, 600),
      const Size(1280, 800),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(MaterialApp(home: home));
      await tester.pumpAndSettle();
      final layoutException = tester.takeException();
      final exceptionDetails = layoutException is FlutterError
          ? layoutException.diagnostics
                .map((diagnostic) => diagnostic.toString())
                .join('\n')
          : '$layoutException';
      expect(
        layoutException,
        isNull,
        reason: 'Overflow at $size: $exceptionDetails',
      );

      for (final item in [
        'Search',
        'Your Library',
        'Liked Songs',
        'Recently Played',
        'Albums',
        'Playlists',
        'Spotify',
        'Settings',
        'Home',
      ]) {
        final navigation = find.byKey(ValueKey('navigation-$item'));
        await tester.ensureVisible(navigation);
        await tester.tap(navigation);
        await tester.pumpAndSettle();
        final navigationException = tester.takeException();
        expect(
          navigationException,
          isNull,
          reason: 'Navigation to $item overflowed at $size',
        );
      }

      final albumsNavigation = find.byKey(const ValueKey('navigation-Albums'));
      await tester.ensureVisible(albumsNavigation);
      await tester.tap(albumsNavigation);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Responsive album').first);
      await tester.pumpAndSettle();
      expect(find.text('Responsive track'), findsOneWidget);
      expect(
        tester.takeException(),
        isNull,
        reason: 'Album details overflowed at $size',
      );
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      final playlistNavigation = find.byKey(
        const ValueKey('navigation-playlist-responsive-playlist'),
      );
      await tester.ensureVisible(playlistNavigation);
      await tester.tap(playlistNavigation);
      await tester.pumpAndSettle();
      expect(find.text('Responsive track'), findsOneWidget);
      expect(
        tester.takeException(),
        isNull,
        reason: 'Playlist detail overflowed at $size',
      );
    }
  });
}
