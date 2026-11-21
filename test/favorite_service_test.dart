import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:euca_player/services/favorite_service.dart';

void main() {
  test('persists and restores favorite track paths', () async {
    final directory = await Directory.systemTemp.createTemp(
      'euca-favorites-test-',
    );
    addTearDown(() => directory.delete(recursive: true));

    final service = FavoriteService(storageDirectory: directory);
    const paths = {'music/one.mp3', 'music/two.mp3'};

    await service.saveFavoritePaths(paths);
    final restored = await service.loadFavoritePaths();

    expect(restored, paths);
  });

  test('preserves favorites when an atomic save fails', () async {
    final directory = await Directory.systemTemp.createTemp(
      'euca-favorites-save-failure-',
    );
    addTearDown(() => directory.delete(recursive: true));

    final service = FavoriteService(storageDirectory: directory);
    const original = {'music/original.mp3'};
    await service.saveFavoritePaths(original);

    final blockedBackup = Directory(
      '${directory.path}${Platform.pathSeparator}favorites.json.bak',
    );
    await blockedBackup.create();
    await File('${blockedBackup.path}${Platform.pathSeparator}blocker')
        .writeAsString('keep');

    await expectLater(
      service.saveFavoritePaths({'music/new.mp3'}),
      throwsA(isA<FileSystemException>()),
    );
    expect(await service.loadFavoritePaths(), original);
  });
}
