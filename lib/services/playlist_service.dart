import 'dart:io';

import '../models/music_playlist.dart';
import 'atomic_json_file.dart';

class PlaylistService {
  PlaylistService({Directory? storageDirectory})
    : _storageDirectoryOverride = storageDirectory;

  final Directory? _storageDirectoryOverride;

  Future<List<MusicPlaylist>> loadPlaylists() async {
    final file = await _playlistFile();
    return await AtomicJsonFile(file).read((decoded) {
          if (decoded is! List) {
            throw const FormatException('Playlist data must be a list.');
          }
          return decoded
              .map((value) {
                if (value is! Map) {
                  throw const FormatException('Playlist must be an object.');
                }
                return MusicPlaylist.fromJson(Map<String, dynamic>.from(value));
              })
              .toList(growable: false);
        }) ??
        const [];
  }

  Future<void> savePlaylists(List<MusicPlaylist> playlists) async {
    final file = await _playlistFile();
    await AtomicJsonFile(file)
        .write(playlists.map((playlist) => playlist.toJson()).toList());
  }

  Future<File> _playlistFile() async {
    final directory = _storageDirectoryOverride ?? _defaultStorageDirectory();
    await directory.create(recursive: true);
    return File('${directory.path}${Platform.pathSeparator}playlists.json');
  }

  Directory _defaultStorageDirectory() {
    final environment = Platform.environment;
    late final String? basePath;
    if (Platform.isWindows) {
      basePath =
          environment['APPDATA'] ??
          _joinPath(environment['USERPROFILE'], 'AppData', 'Roaming');
    } else if (Platform.isMacOS) {
      basePath = _joinPath(
        environment['HOME'],
        'Library',
        'Application Support',
      );
    } else if (Platform.isLinux) {
      basePath =
          environment['XDG_DATA_HOME'] ??
          _joinPath(environment['HOME'], '.local', 'share');
    } else {
      basePath = null;
    }

    if (basePath == null) {
      throw FileSystemException(
        'Could not locate a per-user data directory for playlists.',
      );
    }
    return Directory('$basePath${Platform.pathSeparator}EUCA Player');
  }

  String? _joinPath(String? basePath, String first, String second) {
    if (basePath == null) {
      return null;
    }
    return '$basePath${Platform.pathSeparator}$first'
        '${Platform.pathSeparator}$second';
  }
}
