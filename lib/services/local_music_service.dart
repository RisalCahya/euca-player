import 'dart:io';
import 'dart:typed_data';

import 'package:audiotags/audiotags.dart';
import 'package:file_selector/file_selector.dart';

import '../models/track.dart';

typedef MusicDirectoryLister = Stream<FileSystemEntity> Function(
  Directory directory,
);
typedef MusicTagReader = Future<Tag?> Function(String path);

class MusicScanResult {
  const MusicScanResult({
    required this.tracks,
    required this.metadataErrorCount,
    required this.failedFolderCount,
  });

  final List<Track> tracks;
  final int metadataErrorCount;
  final int failedFolderCount;
}

class MusicScanException implements Exception {
  const MusicScanException({required this.cause, required this.partialResult});

  final FileSystemException cause;
  final MusicScanResult partialResult;

  @override
  String toString() => 'Music scan failed: ${cause.message}';
}

class LocalMusicService {
  LocalMusicService({
    MusicDirectoryLister? directoryLister,
    MusicTagReader? tagReader,
  }) : _directoryLister =
           directoryLister ??
           ((directory) => directory.list(followLinks: false)),
       _tagReader = tagReader ?? AudioTags.read;

  final MusicDirectoryLister _directoryLister;
  final MusicTagReader _tagReader;

  static const _supportedExtensions = {
    '.aac',
    '.aif',
    '.aiff',
    '.flac',
    '.m4a',
    '.mp3',
    '.ogg',
    '.opus',
    '.wav',
    '.wma',
  };

  Future<String?> chooseFolder({String? initialDirectory}) {
    return getDirectoryPath(initialDirectory: initialDirectory);
  }

  Future<MusicScanResult> scanFolder(String folderPath) async {
    final directory = Directory(folderPath);
    if (!await directory.exists()) {
      throw FileSystemException('Folder does not exist', folderPath);
    }

    final tracks = <Track>[];
    var metadataErrorCount = 0;
    var failedFolderCount = 0;
    final pendingDirectories = <Directory>[directory];

    MusicScanResult result() {
      tracks.sort(
        (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
      );
      return MusicScanResult(
        tracks: List.unmodifiable(tracks),
        metadataErrorCount: metadataErrorCount,
        failedFolderCount: failedFolderCount,
      );
    }

    while (pendingDirectories.isNotEmpty) {
      final currentDirectory = pendingDirectories.removeLast();
      try {
        await for (final entity in _directoryLister(currentDirectory)) {
          if (entity is Directory) {
            pendingDirectories.add(entity);
            continue;
          }
          if (entity is! File) {
            continue;
          }

          final fileName = entity.uri.pathSegments.last;
          final extensionIndex = fileName.lastIndexOf('.');
          if (extensionIndex < 0 ||
              !_supportedExtensions.contains(
                fileName.substring(extensionIndex).toLowerCase(),
              )) {
            continue;
          }

          Tag? tag;
          try {
            tag = await _tagReader(entity.path);
          } on AudioTagsError {
            metadataErrorCount++;
          } on FileSystemException {
            metadataErrorCount++;
          }

          final durationSeconds = tag?.duration;
          tracks.add(
            Track(
              path: entity.path,
              title:
                  _nonEmpty(tag?.title) ??
                  fileName.substring(0, extensionIndex),
              artist: _nonEmpty(tag?.trackArtist) ?? 'Unknown artist',
              album: _nonEmpty(tag?.album) ?? 'Unknown album',
              duration: durationSeconds == null
                  ? null
                  : Duration(seconds: durationSeconds),
              artwork: _extractArtwork(tag),
            ),
          );
        }
      } on FileSystemException catch (error) {
        if (currentDirectory.path == directory.path) {
          throw MusicScanException(cause: error, partialResult: result());
        }
        failedFolderCount++;
      }
    }

    return result();
  }

  String? _nonEmpty(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  Uint8List? _extractArtwork(Tag? tag) {
    final pictures = tag?.pictures;
    if (pictures == null) {
      return null;
    }

    for (final picture in pictures) {
      if (picture.pictureType == PictureType.coverFront &&
          picture.bytes.isNotEmpty) {
        return picture.bytes;
      }
    }
    for (final picture in pictures) {
      if (picture.bytes.isNotEmpty) {
        return picture.bytes;
      }
    }
    return null;
  }
}
