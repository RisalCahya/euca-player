import 'package:flutter/material.dart';

import '../design_system.dart';
import '../models/track.dart';

const Color _albumsLime = EucaColors.cyan;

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
    return AuroraSurface(
      radius: EucaRadii.medium,
      child: Material(color: Colors.transparent, child: child),
    );
  }

  Widget _artwork(Track track, {double size = 52}) {
    final artwork = track.artwork;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: EucaColors.backgroundSoft,
        borderRadius: BorderRadius.circular(EucaRadii.small),
      ),
      clipBehavior: Clip.antiAlias,
      child: artwork == null
          ? Icon(Icons.album, color: _albumsLime, size: size * .5)
          : Image.memory(
              artwork,
              fit: BoxFit.cover,
              cacheWidth: (size * 2).round(),
              cacheHeight: (size * 2).round(),
              errorBuilder: (context, error, stackTrace) =>
                  Icon(Icons.album, color: _albumsLime, size: size * .5),
            ),
    );
  }

  Widget _albumCard(BuildContext context, _AlbumGroup album) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('${album.artist}\u0000${album.title}'),
        borderRadius: BorderRadius.circular(EucaRadii.medium),
        onTap: () => _showAlbumTracks(context, album),
        child: AuroraSurface(
          radius: EucaRadii.medium,
          padding: const EdgeInsets.all(EucaSpace.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: SizedBox(
                  width: double.infinity,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(EucaRadii.small),
                    child: _artwork(album.artworkTrack, size: 132),
                  ),
                ),
              ),
              const SizedBox(height: EucaSpace.sm),
              Text(
                album.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 3),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      album.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  Text(
                    '${album.tracks.length}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.music_note_rounded,
                    size: 14,
                    color: EucaColors.subduedText,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showAlbumTracks(BuildContext context, _AlbumGroup album) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: EucaColors.backgroundSoft,
        title: Text(album.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        content: SizedBox(
          width: 460,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 420),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: album.tracks.length,
              separatorBuilder: (context, index) =>
                  const Divider(height: 1, color: EucaColors.border),
              itemBuilder: (context, index) {
                final track = album.tracks[index];
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: _artwork(track, size: 42),
                  title: Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(_formatDuration(track.duration)),
                  onTap: () {
                    Navigator.of(dialogContext).pop();
                    widget.onTrackSelected(track);
                  },
                  trailing: IconButton(
                    tooltip: 'Add to playlist',
                    onPressed: () => widget.onAddTrackToPlaylist(track),
                    icon: const Icon(Icons.playlist_add_rounded),
                  ),
                );
              },
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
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
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                '${albums.length} ${albums.length == 1 ? 'album' : 'albums'}',
                style: const TextStyle(
                  color: EucaColors.secondaryText,
                  fontSize: 11,
                ),
              ),
            ],
          ),
          const SizedBox(height: EucaSpace.md),
          _glassPanel(
            child: TextField(
              onChanged: (value) => setState(() => _query = value),
              style: const TextStyle(fontSize: 12),
              decoration: const InputDecoration(
                hintText: 'Search albums, artists, or tracks',
                hintStyle: TextStyle(
                  color: EucaColors.subduedText,
                  fontSize: 11,
                ),
                prefixIcon: Icon(
                  Icons.search_rounded,
                  size: 19,
                  color: EucaColors.cyan,
                ),
                border: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
          const SizedBox(height: EucaSpace.sm),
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
                          color: EucaColors.secondaryText,
                          fontSize: 12,
                        ),
                      ),
                    )
                  : LayoutBuilder(
                      builder: (context, constraints) {
                        final crossAxisCount = constraints.maxWidth < 380
                            ? 1
                            : constraints.maxWidth < 620
                            ? 2
                            : constraints.maxWidth < 900
                            ? 3
                            : 4;
                        return GridView.builder(
                          padding: const EdgeInsets.all(EucaSpace.sm),
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: crossAxisCount,
                                crossAxisSpacing: EucaSpace.sm,
                                mainAxisSpacing: EucaSpace.sm,
                                mainAxisExtent: 220,
                              ),
                          itemCount: albums.length,
                          itemBuilder: (context, index) =>
                              _albumCard(context, albums[index]),
                        );
                      },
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

  Track get artworkTrack => tracks.firstWhere(
    (track) => track.artwork != null,
    orElse: () => tracks.first,
  );
}
