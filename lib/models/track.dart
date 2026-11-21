import 'dart:typed_data';

class Track {
  const Track({
    required this.path,
    required this.title,
    required this.artist,
    required this.album,
    this.duration,
    this.artwork,
  });

  final String path;
  final String title;
  final String artist;
  final String album;
  final Duration? duration;
  final Uint8List? artwork;
}
