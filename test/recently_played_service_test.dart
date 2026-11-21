import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:euca_player/services/recently_played_service.dart';

void main() {
  test(
    'persists recently played paths and moves repeats to the front',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'euca-recently-played-test-',
      );
      addTearDown(() => directory.delete(recursive: true));

      final service = RecentlyPlayedService(storageDirectory: directory);
      await service.recordPlayedPath(r'music\first.mp3');
      await service.recordPlayedPath(r'music\second.mp3');
      final updatedPaths = await service.recordPlayedPath(r'music\first.mp3');

      expect(updatedPaths, [r'music\first.mp3', r'music\second.mp3']);
      expect(
        await RecentlyPlayedService(storageDirectory: directory)
            .loadTrackPaths(),
        [r'music\first.mp3', r'music\second.mp3'],
      );
    },
  );
}
