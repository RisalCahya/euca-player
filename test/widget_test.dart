// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:euca_player/main.dart';
import 'package:euca_player/models/music_playlist.dart';
import 'package:euca_player/models/track.dart';
import 'package:euca_player/services/favorite_service.dart';
import 'package:euca_player/services/local_music_service.dart';
import 'package:euca_player/services/playlist_service.dart';
import 'package:euca_player/services/recently_played_service.dart';
import 'package:euca_player/services/settings_service.dart';
import 'package:euca_player/services/spotify_service.dart';
import 'package:euca_player/widgets/albums_view.dart';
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
  int transferRequests = 0;
  int pauseRequests = 0;
  int deviceRequests = 0;
  int playbackRequests = 0;
  int activePlaybackRequests = 0;
  int maxActivePlaybackRequests = 0;
  int deviceVolume = 35;
  bool playbackIsPlaying = true;
  String playbackDeviceId = 'active-device';
  String? lastPauseDeviceId;
  final List<int> volumeRequests = [];
  Completer<void>? volumeRequestCompleter;
  Completer<SpotifyPlaybackState?>? nextPlaybackCompleter;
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
    progressMs: 30000,
    track: const SpotifyTrack(
      name: 'Test Track',
      artists: ['EUCA Artist'],
      albumName: 'Test Album',
      artworkUrl: null,
      durationMs: 180000,
    ),
    device: SpotifyDevice(
      id: deviceId,
      name: deviceId == 'active-device' ? 'Living Room' : 'Desktop',
      type: deviceId == 'active-device' ? 'Speaker' : 'Computer',
      isActive: true,
      isRestricted: false,
      volumePercent: deviceId == 'active-device' ? 35 : 55,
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
  Future<void> pause({String? deviceId}) async {
    pauseRequests++;
    lastPauseDeviceId = deviceId;
    if (pauseError != null) {
      throw pauseError!;
    }
    playbackIsPlaying = false;
  }

  @override
  Future<void> skipToNext({String? deviceId}) async {
    nextRequests++;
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

void main() {
  testWidgets('shows Local Music and an idle player', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const EucaPlayerApp());

    expect(find.text('Choose folder'), findsOneWidget);
    expect(find.text('Choose a folder to scan your music.'), findsOneWidget);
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

  testWidgets('opens Music Library from the sidebar', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const EucaPlayerApp());
    await tester.tap(find.text('Your Library'));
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
    expect(find.text('Settings'), findsOneWidget);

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
      scrollable: find.descendant(
        of: find.byType(CustomScrollView).first,
        matching: find.byType(Scrollable),
      ),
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
    expect(find.text('Spotify User'), findsOneWidget);

    final devicesBeforeReturn = spotifyService.deviceRequests;
    final playbackBeforeReturn = spotifyService.playbackRequests;
    await tester.tap(find.byKey(const ValueKey('navigation-Settings')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('navigation-Spotify')));
    await tester.pumpAndSettle();
    expect(spotifyService.deviceRequests, greaterThan(devicesBeforeReturn));
    expect(spotifyService.playbackRequests, greaterThan(playbackBeforeReturn));

    expect(find.text('Test Track'), findsOneWidget);
    expect(find.text('Living Room'), findsWidgets);

    await tester.ensureVisible(find.byKey(const ValueKey('spotify-next')));
    await tester.tap(find.byKey(const ValueKey('spotify-next')));
    await tester.pumpAndSettle();
    expect(spotifyService.nextRequests, 1);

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

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SpotifyControllerView(service: spotifyService)),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Spotify Premium is required to use Connect playback controls.',
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<IconButton>(find.byKey(const ValueKey('spotify-next')))
          .onPressed,
      isNull,
    );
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

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SpotifyControllerView(service: spotifyService)),
      ),
    );
    await tester.pumpAndSettle();

    final sliderFinder = find.byKey(const ValueKey('spotify-volume'));
    var slider = tester.widget<Slider>(sliderFinder);
    slider.onChanged!(65);
    await tester.pump();
    expect(find.text('65%'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    expect(spotifyService.volumeRequests, [65]);

    slider = tester.widget<Slider>(sliderFinder);
    slider.onChanged!(82);
    await tester.pump();
    expect(find.text('82%'), findsOneWidget);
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

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SpotifyControllerView(service: spotifyService)),
      ),
    );
    await tester.pumpAndSettle();

    final slider = tester.widget<Slider>(
      find.byKey(const ValueKey('spotify-volume')),
    );
    slider.onChanged!(70);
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

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SpotifyControllerView(service: spotifyService)),
      ),
    );
    await tester.pumpAndSettle();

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

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: SpotifyControllerView(service: spotifyService)),
        ),
      );
      await tester.pumpAndSettle();

      final stalePlayback = Completer<SpotifyPlaybackState?>();
      spotifyService.nextPlaybackCompleter = stalePlayback;
      await tester.pump(const Duration(seconds: 15));
      expect(spotifyService.playbackRequests, 2);

      await tester.ensureVisible(find.byKey(const ValueKey('spotify-pause')));
      await tester.tap(find.byKey(const ValueKey('spotify-pause')));
      await tester.pump();
      expect(spotifyService.pauseRequests, 1);
      expect(spotifyService.playbackRequests, 2);

      stalePlayback.complete(spotifyService.playbackSnapshot(isPlaying: true));
      await tester.pumpAndSettle();

      expect(spotifyService.playbackRequests, 3);
      expect(spotifyService.maxActivePlaybackRequests, 1);
      expect(find.text('Paused'), findsOneWidget);
    },
  );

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

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SpotifyControllerView(service: spotifyService)),
      ),
    );
    await tester.pumpAndSettle();

    spotifyService.playbackDeviceId = 'other-device';
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();

    expect(spotifyService.deviceRequests, 2);
    await tester.ensureVisible(find.byKey(const ValueKey('spotify-pause')));
    await tester.tap(find.byKey(const ValueKey('spotify-pause')));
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

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SpotifyControllerView(service: spotifyService)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const ValueKey('spotify-pause')));
    await tester.tap(find.byKey(const ValueKey('spotify-pause')));
    await tester.pumpAndSettle();

    expect(find.textContaining('current track or device'), findsOneWidget);
    expect(find.textContaining('Restriction violated'), findsOneWidget);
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
      const Color(0xFFB9F66A),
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

    final home = EucaHome(
      playlistService: _MemoryPlaylistService(),
      favoriteService: _MemoryFavoriteService(),
      recentlyPlayedService: _MemoryRecentlyPlayedService(),
      settingsService: _MemorySettingsService(),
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
      expect(tester.takeException(), isNull, reason: 'Overflow at $size');
    }
  });
}
