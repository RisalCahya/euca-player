import 'dart:io';

import 'atomic_json_file.dart';

class FavoriteService {
  FavoriteService({Directory? storageDirectory})
    : _storageDirectoryOverride = storageDirectory;

  final Directory? _storageDirectoryOverride;

  Future<Set<String>> loadFavoritePaths() async {
    final file = await _favoritesFile();
    return await AtomicJsonFile(file).read((decoded) {
          if (decoded is! List || decoded.any((path) => path is! String)) {
            throw const FormatException(
              'Favorite data must be a list of paths.',
            );
          }
          return decoded.cast<String>().toSet();
        }) ??
        <String>{};
  }

  Future<void> saveFavoritePaths(Set<String> paths) async {
    final file = await _favoritesFile();
    final sortedPaths = paths.toList()..sort();
    await AtomicJsonFile(file).write(sortedPaths);
  }

  Future<File> _favoritesFile() async {
    final directory = _storageDirectoryOverride ?? _defaultStorageDirectory();
    await directory.create(recursive: true);
    return File('${directory.path}${Platform.pathSeparator}favorites.json');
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
        'Could not locate a per-user data directory for favorites.',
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
