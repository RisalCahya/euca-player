import 'track.dart';

class MusicPlaylist {
  const MusicPlaylist({
    required this.id,
    required this.name,
    required this.tracks,
  });

  final String id;
  final String name;
  final List<Track> tracks;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'tracks': tracks.map(_trackToJson).toList(growable: false),
  };

  factory MusicPlaylist.fromJson(Map<String, dynamic> json) {
    final rawTracks = json['tracks'];
    if (rawTracks is! List) {
      throw const FormatException('Playlist tracks must be a list.');
    }

    return MusicPlaylist(
      id: _requiredString(json, 'id'),
      name: _requiredString(json, 'name'),
      tracks: rawTracks
          .map((value) {
            if (value is! Map) {
              throw const FormatException('Playlist track must be an object.');
            }
            return _trackFromJson(Map<String, dynamic>.from(value));
          })
          .toList(growable: false),
    );
  }
}

Map<String, Object?> _trackToJson(Track track) => {
  'path': track.path,
  'title': track.title,
  'artist': track.artist,
  'album': track.album,
  'durationMilliseconds': track.duration?.inMilliseconds,
};

Track _trackFromJson(Map<String, dynamic> json) {
  final durationValue = json['durationMilliseconds'];
  if (durationValue != null && durationValue is! int) {
    throw const FormatException('Playlist track duration must be an integer.');
  }

  return Track(
    path: _requiredString(json, 'path'),
    title: _requiredString(json, 'title'),
    artist: _requiredString(json, 'artist'),
    album: _requiredString(json, 'album'),
    duration: durationValue == null
        ? null
        : Duration(milliseconds: durationValue),
  );
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String) {
    throw FormatException('Playlist field "$key" must be a string.');
  }
  return value;
}
