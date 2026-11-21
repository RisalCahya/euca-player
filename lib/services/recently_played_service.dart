import 'dart:io';

import 'atomic_json_file.dart';

class RecentlyPlayedService {
  RecentlyPlayedService({Directory? storageDirectory})
    : _storageDirectoryOverride = storageDirectory;

  final Directory? _storageDirectoryOverride;
  Future<void> _recordQueue = Future<void>.value();

  Future<List<String>> loadTrackPaths() async {
    final file = await _recentlyPlayedFile();
    return await AtomicJsonFile(file).read((decoded) {
          if (decoded is! List || decoded.any((path) => path is! String)) {
            throw const FormatException(
              'Recently played data must be a list of paths.',
            );
          }
          return decoded.cast<String>();
        }) ??
        const [];
  }

  Future<void> saveTrackPaths(List<String> paths) async {
    final file = await _recentlyPlayedFile();
    await AtomicJsonFile(file).write(paths);
  }

  Future<List<String>> recordPlayedPath(String path) {
    final operation = _recordQueue.then(
      (_) async {
        final currentPaths = await loadTrackPaths();
        final updatedPaths = [
          path,
          ...currentPaths.where((savedPath) => savedPath != path),
        ];
        await saveTrackPaths(updatedPaths);
        return updatedPaths;
      },
    );
    _recordQueue = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }

  Future<File> _recentlyPlayedFile() async {
    final directory = _storageDirectoryOverride ?? _defaultStorageDirectory();
    await directory.create(recursive: true);
    return File(
      '${directory.path}${Platform.pathSeparator}recently_played.json',
    );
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
        'Could not locate a per-user data directory for recently played tracks.',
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
