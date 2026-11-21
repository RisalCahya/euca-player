import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:euca_player/models/music_playlist.dart';
import 'package:euca_player/models/track.dart';
import 'package:euca_player/services/playlist_service.dart';

void main() {
  test('persists and restores playlists and track metadata', () async {
    final directory = await Directory.systemTemp.createTemp(
      'euca-playlists-test-',
    );
    addTearDown(() => directory.delete(recursive: true));

    final service = PlaylistService(storageDirectory: directory);
    const playlist = MusicPlaylist(
      id: 'playlist-1',
      name: 'Favorites',
      tracks: [
        Track(
          path: 'music/song.mp3',
          title: 'Song',
          artist: 'Artist',
          album: 'Album',
          duration: Duration(seconds: 185),
        ),
      ],
    );

    await service.savePlaylists(const [playlist]);
    final restored = await service.loadPlaylists();

    expect(restored, hasLength(1));
    expect(restored.single.name, playlist.name);
    expect(restored.single.tracks.single.path, 'music/song.mp3');
    expect(
      restored.single.tracks.single.duration,
      const Duration(seconds: 185),
    );
  });

  test(
    'preserves the current playlist file when an atomic save fails',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'euca-playlists-save-failure-',
      );
      addTearDown(() => directory.delete(recursive: true));

      final service = PlaylistService(storageDirectory: directory);
      const original = MusicPlaylist(
        id: 'original',
        name: 'Original',
        tracks: [],
      );
      await service.savePlaylists(const [original]);

      final blockedBackup = Directory(
        '${directory.path}${Platform.pathSeparator}playlists.json.bak',
      );
      await blockedBackup.create();
      await File('${blockedBackup.path}${Platform.pathSeparator}blocker')
          .writeAsString('keep');

      await expectLater(
        service.savePlaylists(const [
          MusicPlaylist(id: 'new', name: 'New', tracks: []),
        ]),
        throwsA(isA<FileSystemException>()),
      );
      final restored = (await service.loadPlaylists()).single;
      expect(restored.id, original.id);
      expect(restored.name, original.name);
    },
  );

  test('recovers playlists from backup if the main file is missing', () async {
    final directory = await Directory.systemTemp.createTemp(
      'euca-playlists-recovery-',
    );
    addTearDown(() => directory.delete(recursive: true));

    final service = PlaylistService(storageDirectory: directory);
    const original = MusicPlaylist(
      id: 'original',
      name: 'Original',
      tracks: [],
    );
    final backup = File(
      '${directory.path}${Platform.pathSeparator}playlists.json.bak',
    );
    await backup.writeAsString('[${_playlistJson(original)}]');

    final restored = (await service.loadPlaylists()).single;
    expect(restored.id, original.id);
    expect(restored.name, original.name);
    expect(
      await File('${directory.path}${Platform.pathSeparator}playlists.json')
          .exists(),
      isTrue,
    );
  });

  test('recovers a corrupt playlist file from a valid backup', () async {
    final directory = await Directory.systemTemp.createTemp(
      'euca-playlists-corrupt-recovery-',
    );
    addTearDown(() => directory.delete(recursive: true));

    const original = MusicPlaylist(
      id: 'backup',
      name: 'Backup playlist',
      tracks: [],
    );
    await File('${directory.path}${Platform.pathSeparator}playlists.json')
        .writeAsString('not valid json');
    await File('${directory.path}${Platform.pathSeparator}playlists.json.bak')
        .writeAsString('[${_playlistJson(original)}]');

    final service = PlaylistService(storageDirectory: directory);
    final restored = (await service.loadPlaylists()).single;

    expect(restored.id, original.id);
    expect(restored.name, original.name);
    expect(
      await File('${directory.path}${Platform.pathSeparator}playlists.json')
          .readAsString(),
      '[${_playlistJson(original)}]',
    );
  });
}

String _playlistJson(MusicPlaylist playlist) =>
    '{"id":"${playlist.id}","name":"${playlist.name}","tracks":[]}';
