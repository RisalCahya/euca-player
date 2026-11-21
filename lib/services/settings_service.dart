import 'dart:io';

import 'atomic_json_file.dart';

class AppSettings {
  const AppSettings({this.musicFolderPath, this.defaultVolume = 0.7});

  static const defaults = AppSettings();

  final String? musicFolderPath;
  final double defaultVolume;

  AppSettings copyWith({
    String? musicFolderPath,
    bool clearMusicFolderPath = false,
    double? defaultVolume,
  }) {
    return AppSettings(
      musicFolderPath: clearMusicFolderPath
          ? null
          : musicFolderPath ?? this.musicFolderPath,
      defaultVolume: defaultVolume ?? this.defaultVolume,
    );
  }

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final folderPath = json['musicFolderPath'];
    if (folderPath != null && folderPath is! String) {
      throw const FormatException('Music folder path must be a string.');
    }

    final volume = json['defaultVolume'];
    if (volume != null && volume is! num) {
      throw const FormatException('Default volume must be a number.');
    }
    final parsedVolume = (volume as num?)?.toDouble() ?? defaults.defaultVolume;
    if (!parsedVolume.isFinite || parsedVolume < 0 || parsedVolume > 1) {
      throw const FormatException('Default volume must be between 0 and 1.');
    }

    return AppSettings(
      musicFolderPath: folderPath as String?,
      defaultVolume: parsedVolume,
    );
  }

  Map<String, Object?> toJson() => {
    'musicFolderPath': musicFolderPath,
    'defaultVolume': defaultVolume,
  };

  @override
  bool operator ==(Object other) =>
      other is AppSettings &&
      other.musicFolderPath == musicFolderPath &&
      other.defaultVolume == defaultVolume;

  @override
  int get hashCode => Object.hash(musicFolderPath, defaultVolume);
}

class SettingsService {
  SettingsService({Directory? storageDirectory})
    : _storageDirectoryOverride = storageDirectory;

  final Directory? _storageDirectoryOverride;

  Future<AppSettings> loadSettings() async {
    final file = await _settingsFile();
    return await AtomicJsonFile(file).read((decoded) {
          if (decoded is! Map) {
            throw const FormatException('Settings data must be an object.');
          }
          return AppSettings.fromJson(Map<String, dynamic>.from(decoded));
        }) ??
        AppSettings.defaults;
  }

  Future<void> saveSettings(AppSettings settings) async {
    final file = await _settingsFile();
    await AtomicJsonFile(file).write(settings.toJson());
  }

  Future<AppSettings> resetSettings() async {
    final file = await _settingsFile();
    await AtomicJsonFile(file).write(AppSettings.defaults.toJson());
    return AppSettings.defaults;
  }

  Future<File> _settingsFile() async {
    final directory = _storageDirectoryOverride ?? _defaultStorageDirectory();
    await directory.create(recursive: true);
    return File('${directory.path}${Platform.pathSeparator}settings.json');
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
        'Could not locate a per-user data directory for settings.',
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
