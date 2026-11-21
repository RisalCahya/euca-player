import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:euca_player/services/atomic_json_file.dart';

void main() {
  test(
    'restores the original file if replacement fails after backup',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'euca-atomic-json-test-',
      );
      addTearDown(() => directory.delete(recursive: true));

      final target = File(
        '${directory.path}${Platform.pathSeparator}data.json',
      );
      const originalJson = '{"value":"original"}';
      await target.writeAsString(originalJson);

      final atomicFile = AtomicJsonFile(
        target,
        renameFile: (source, destination) {
          if (source.path.contains('.tmp-') && destination == target.path) {
            throw FileSystemException(
              'Simulated replacement failure',
              source.path,
            );
          }
          return source.rename(destination);
        },
      );

      await expectLater(
        atomicFile.write({'value': 'new'}),
        throwsA(isA<FileSystemException>()),
      );

      expect(await target.readAsString(), originalJson);
      expect(await File('${target.path}.bak').exists(), isFalse);
    },
  );
}
