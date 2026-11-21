import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:euca_player/services/local_music_service.dart';

void main() {
  test(
    'continues scanning accessible folders after a subfolder error',
    () async {
      final root = await Directory.systemTemp.createTemp('euca-music-scan-');
      addTearDown(() => root.delete(recursive: true));

      final blockedFolder = Directory(
        '${root.path}${Platform.pathSeparator}blocked',
      );
      final availableFolder = Directory(
        '${root.path}${Platform.pathSeparator}available',
      );
      await blockedFolder.create();
      await availableFolder.create();
      final partialTrackFile = File(
        '${blockedFolder.path}${Platform.pathSeparator}Partial Song.mp3',
      );
      await partialTrackFile.writeAsBytes([1, 2, 3]);
      final trackFile = File(
        '${availableFolder.path}${Platform.pathSeparator}Found Song.mp3',
      );
      await trackFile.writeAsBytes([1, 2, 3]);

      final service = LocalMusicService(
        directoryLister: (directory) async* {
          if (directory.path == blockedFolder.path) {
            yield partialTrackFile;
            throw FileSystemException('Access denied', directory.path);
          }
          yield* directory.list(followLinks: false);
        },
        tagReader: (_) async => null,
      );

      final result = await service.scanFolder(root.path);

      expect(result.tracks, hasLength(2));
      expect(
        result.tracks.map((track) => track.title),
        containsAll(['Found Song', 'Partial Song']),
      );
      expect(
        result.tracks.map((track) => track.path),
        containsAll([trackFile.path, partialTrackFile.path]),
      );
      expect(result.failedFolderCount, 1);
    },
  );

  test(
    'reports root scan errors separately and retains partial tracks',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'euca-music-root-error-',
      );
      addTearDown(() => root.delete(recursive: true));
      final trackFile = File(
        '${root.path}${Platform.pathSeparator}Partial.mp3',
      );
      await trackFile.writeAsBytes([1, 2, 3]);

      final service = LocalMusicService(
        directoryLister: (directory) async* {
          yield trackFile;
          throw FileSystemException('Root scan failed', directory.path);
        },
        tagReader: (_) async => null,
      );

      late MusicScanException scanError;
      try {
        await service.scanFolder(root.path);
        fail('Expected the root scan to fail.');
      } on MusicScanException catch (error) {
        scanError = error;
      }

      expect(scanError.cause.message, 'Root scan failed');
      expect(scanError.partialResult.tracks.single.title, 'Partial');
      expect(scanError.partialResult.failedFolderCount, 0);
    },
  );
}
