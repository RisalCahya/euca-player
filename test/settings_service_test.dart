import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:euca_player/services/settings_service.dart';

void main() {
  test('persists settings and restores defaults after reset', () async {
    final directory = await Directory.systemTemp.createTemp(
      'euca-settings-test-',
    );
    addTearDown(() => directory.delete(recursive: true));

    final service = SettingsService(storageDirectory: directory);
    const settings = AppSettings(
      musicFolderPath: r'C:\Music',
      defaultVolume: 0.42,
    );

    expect(await service.loadSettings(), AppSettings.defaults);
    await service.saveSettings(settings);
    expect(await service.loadSettings(), settings);

    expect(await service.resetSettings(), AppSettings.defaults);
    expect(await service.loadSettings(), AppSettings.defaults);
    await service.saveSettings(settings);
    expect(await service.loadSettings(), settings);
    await service.resetSettings();
    expect(await service.loadSettings(), AppSettings.defaults);
  });

  test('rejects an out-of-range default volume', () async {
    final directory = await Directory.systemTemp.createTemp(
      'euca-invalid-settings-test-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final file = File(
      '${directory.path}${Platform.pathSeparator}settings.json',
    );
    await file.writeAsString('{"defaultVolume": 1.5}');

    final service = SettingsService(storageDirectory: directory);

    await expectLater(service.loadSettings(), throwsFormatException);
  });

  test('preserves settings when an atomic save fails', () async {
    final directory = await Directory.systemTemp.createTemp(
      'euca-settings-save-failure-',
    );
    addTearDown(() => directory.delete(recursive: true));

    final service = SettingsService(storageDirectory: directory);
    const original = AppSettings(
      musicFolderPath: r'C:\Original',
      defaultVolume: 0.4,
    );
    await service.saveSettings(original);

    final blockedBackup = Directory(
      '${directory.path}${Platform.pathSeparator}settings.json.bak',
    );
    await blockedBackup.create();
    await File('${blockedBackup.path}${Platform.pathSeparator}blocker')
        .writeAsString('keep');

    await expectLater(
      service.saveSettings(
        const AppSettings(musicFolderPath: r'C:\New', defaultVolume: 0.9),
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(await service.loadSettings(), original);
  });
}
