import 'dart:ui';

import 'package:flutter/material.dart';

import '../models/track.dart';

const Color _albumsLime = Color(0xFFB9F66A);

class AlbumsView extends StatefulWidget {
  const AlbumsView({
    required this.tracks,
    required this.onTrackSelected,
    required this.onAddTrackToPlaylist,
    super.key,
  });

  final List<Track> tracks;
  final ValueChanged<Track> onTrackSelected;
  final ValueChanged<Track> onAddTrackToPlaylist;

  @override
  State<AlbumsView> createState() => _AlbumsViewState();
}

class _AlbumsViewState extends State<AlbumsView> {
  String _query = '';

  List<_AlbumGroup> get _visibleAlbums {
    final albumsByKey = <String, List<Track>>{};
    for (final track in widget.tracks) {
      final album = _displayMetadata(track.album, 'Unknown album');
      final artist = _displayMetadata(track.artist, 'Unknown artist');
      final key = '${artist.toLowerCase()}\u0000${album.toLowerCase()}';
      albumsByKey.putIfAbsent(key, () => []).add(track);
    }

    final query = _query.trim().toLowerCase();
    final albums = albumsByKey.values.map(_AlbumGroup.new).where((album) {
      return query.isEmpty ||
          album.title.toLowerCase().contains(query) ||
          album.artist.toLowerCase().contains(query) ||
          album.tracks.any(
            (track) => track.title.toLowerCase().contains(query),
          );
    }).toList();
    albums.sort((first, second) {
      final titleComparison = first.title.toLowerCase().compareTo(
        second.title.toLowerCase(),
      );
      return titleComparison != 0
          ? titleComparison
          : first.artist.toLowerCase().compareTo(second.artist.toLowerCase());
    });
    return albums;
  }

  String _displayMetadata(String value, String fallback) {
    final normalized = value.trim();
    return normalized.isEmpty ? fallback : normalized;
  }

  String _formatDuration(Duration? duration) {
    if (duration == null) {
      return '--:--';
    }
    return '${duration.inMinutes}:'
        '${duration.inSeconds.remainder(60).toString().padLeft(2, '0')}';
  }

  Widget _glassPanel({required Widget child}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0x55142A2B),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
            child: Material(color: Colors.transparent, child: child),
        ),
      ),
    );
  }

  Widget _artwork(Track track) {
    final artwork = track.artwork;
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: const Color(0xFF28594F),
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: artwork == null
          ? const Icon(Icons.album, color: _albumsLime, size: 28)
          : Image.memory(
              artwork,
              fit: BoxFit.cover,
              cacheWidth: 104,
              cacheHeight: 104,
              errorBuilder: (context, error, stackTrace) =>
                  const Icon(Icons.album, color: _albumsLime, size: 28),
            ),
    );
  }

  Widget _albumTile(_AlbumGroup album) {
    return ExpansionTile(
      key: ValueKey('${album.artist}\u0000${album.title}'),
      leading: _artwork(album.artworkTrack),
      title: Text(
        album.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12),
      ),
      subtitle: Text(
        '${album.artist} • ${album.tracks.length} '
        '${album.tracks.length == 1 ? 'track' : 'tracks'}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Colors.white54, fontSize: 10),
      ),
      iconColor: _albumsLime,
      collapsedIconColor: Colors.white60,
      children: [
        for (final track in album.tracks)
          ListTile(
            dense: true,
            contentPadding: const EdgeInsets.only(left: 76, right: 12),
            title: Text(
              track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11),
            ),
            subtitle: Text(
              _formatDuration(track.duration),
              style: const TextStyle(color: Colors.white54, fontSize: 9),
            ),
            onTap: () => widget.onTrackSelected(track),
            trailing: IconButton(
              tooltip: 'Add to playlist',
              onPressed: () => widget.onAddTrackToPlaylist(track),
              icon: const Icon(Icons.playlist_add, size: 19),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final albums = _visibleAlbums;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Albums',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
              ),
              Text(
                '${albums.length} ${albums.length == 1 ? 'album' : 'albums'}',
                style: const TextStyle(color: Colors.white54, fontSize: 10),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _glassPanel(
            child: TextField(
              onChanged: (value) => setState(() => _query = value),
              style: const TextStyle(fontSize: 11),
              decoration: const InputDecoration(
                hintText: 'Search albums, artists, or tracks',
                hintStyle: TextStyle(color: Colors.white54, fontSize: 10),
                prefixIcon: Icon(Icons.search, size: 18),
                border: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(vertical: 13),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _glassPanel(
              child: albums.isEmpty
                  ? Center(
                      child: Text(
                        widget.tracks.isEmpty
                            ? 'Choose a folder to find albums in your music.'
                            : 'No albums match your search.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 11,
                        ),
                      ),
                    )
                  : ListView.separated(
                      itemCount: albums.length,
                      separatorBuilder: (context, index) => const Divider(
                        height: 1,
                        indent: 76,
                        color: Colors.white10,
                      ),
                      itemBuilder: (context, index) => _albumTile(albums[index]),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AlbumGroup {
  _AlbumGroup(this.tracks)
    : title = tracks.first.album.trim().isEmpty
          ? 'Unknown album'
          : tracks.first.album.trim(),
      artist = tracks.first.artist.trim().isEmpty
          ? 'Unknown artist'
          : tracks.first.artist.trim();

  final List<Track> tracks;
  final String title;
  final String artist;

  Track get artworkTrack =>
      tracks.firstWhere((track) => track.artwork != null, orElse: () => tracks.first);
}
