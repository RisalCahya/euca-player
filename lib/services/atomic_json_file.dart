import 'dart:convert';
import 'dart:io';

class AtomicJsonFile {
  AtomicJsonFile(
    this.file, {
    Future<File> Function(File source, String destination)? renameFile,
  }) : _renameFile =
           renameFile ?? ((source, destination) => source.rename(destination));

  static int _temporaryFileSequence = 0;
  static final Map<String, Future<void>> _pendingWrites = {};

  final File file;
  final Future<File> Function(File source, String destination) _renameFile;

  File get _backupFile => File('${file.path}.bak');

  Future<T?> read<T>(T Function(Object? json) decode) async {
    if (await file.exists()) {
      try {
        return decode(jsonDecode(await file.readAsString()));
      } on FormatException {
        if (!await _backupFile.exists()) {
          rethrow;
        }
        final recovered = await _decodeFile(_backupFile, decode);
        await _restoreBackup();
        return recovered;
      }
    }

    if (!await _backupFile.exists()) {
      return null;
    }
    final recovered = await _decodeFile(_backupFile, decode);
    await _restoreBackup();
    return recovered;
  }

  Future<void> write(Object? json) {
    final previousWrite = _pendingWrites[file.path] ?? Future<void>.value();
    final currentWrite = previousWrite.then<void>(
      (_) => _write(json),
      onError: (Object _, StackTrace _) => _write(json),
    );
    _pendingWrites[file.path] = currentWrite;
    return currentWrite.whenComplete(() {
      if (identical(_pendingWrites[file.path], currentWrite)) {
        _pendingWrites.remove(file.path);
      }
    });
  }

  Future<void> _write(Object? json) async {
    await file.parent.create(recursive: true);
    final temporaryFile = File(
      '${file.path}.tmp-$pid-'
      '${DateTime.now().microsecondsSinceEpoch}-'
      '${_temporaryFileSequence++}',
    );
    var movedOriginalToBackup = false;
    try {
      await temporaryFile.writeAsBytes(
        utf8.encode(jsonEncode(json)),
        flush: true,
      );
      if (await file.exists()) {
        if (await _backupFile.exists()) {
          await _backupFile.delete();
        }
        await _renameFile(file, _backupFile.path);
        movedOriginalToBackup = true;
      }

      await _renameFile(temporaryFile, file.path);
    } catch (_) {
      if (movedOriginalToBackup && await _backupFile.exists()) {
        if (await file.exists()) {
          await file.delete();
        }
        await _renameFile(_backupFile, file.path);
      }
      rethrow;
    } finally {
      if (await temporaryFile.exists()) {
        await temporaryFile.delete();
      }
    }
  }

  Future<T> _decodeFile<T>(File source, T Function(Object? json) decode) async {
    return decode(jsonDecode(await source.readAsString()));
  }

  Future<void> _restoreBackup() async {
    final temporaryFile = File(
      '${file.path}.restore-$pid-'
      '${DateTime.now().microsecondsSinceEpoch}-'
      '${_temporaryFileSequence++}',
    );
    await temporaryFile.writeAsBytes(
      await _backupFile.readAsBytes(),
      flush: true,
    );
    try {
      if (await file.exists()) {
        await file.delete();
      }
      await _renameFile(temporaryFile, file.path);
    } finally {
      if (await temporaryFile.exists()) {
        await temporaryFile.delete();
      }
    }
  }
}
