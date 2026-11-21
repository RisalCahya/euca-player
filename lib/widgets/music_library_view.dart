import 'dart:ui';

import 'package:flutter/material.dart';

import '../models/track.dart';

const Color _libraryLime = Color(0xFFB9F66A);

enum _LibrarySortField { title, artist, album }

class MusicLibraryView extends StatefulWidget {
  const MusicLibraryView({
    required this.tracks,
    required this.onTrackSelected,
    required this.onAddTrackToPlaylist,
    this.title = 'Music Library',
    this.searchHint = 'Search title, artist, or album',
    this.emptyMessage = 'Choose a folder to add music to your library.',
    this.preserveTrackOrder = false,
    this.showSort = true,
    super.key,
  });

  final List<Track> tracks;
  final ValueChanged<Track> onTrackSelected;
  final ValueChanged<Track> onAddTrackToPlaylist;
  final String title;
  final String searchHint;
  final String emptyMessage;
  final bool preserveTrackOrder;
  final bool showSort;

  @override
  State<MusicLibraryView> createState() => _MusicLibraryViewState();
}

class _MusicLibraryViewState extends State<MusicLibraryView> {
  String _query = '';
  _LibrarySortField _sortField = _LibrarySortField.title;

  List<Track> get _visibleTracks {
    final query = _query.trim().toLowerCase();
    final tracks = widget.tracks.where((track) {
      return query.isEmpty ||
          track.title.toLowerCase().contains(query) ||
          track.artist.toLowerCase().contains(query) ||
          track.album.toLowerCase().contains(query);
    }).toList();
    if (!widget.preserveTrackOrder) {
      tracks.sort(_compareTracks);
    }
    return tracks;
  }

  int _compareTracks(Track first, Track second) {
    final firstValue = switch (_sortField) {
      _LibrarySortField.title => first.title,
      _LibrarySortField.artist => first.artist,
      _LibrarySortField.album => first.album,
    };
    final secondValue = switch (_sortField) {
      _LibrarySortField.title => second.title,
      _LibrarySortField.artist => second.artist,
      _LibrarySortField.album => second.album,
    };
    return firstValue.toLowerCase().compareTo(secondValue.toLowerCase());
  }

  String _sortLabel(_LibrarySortField field) {
    return switch (field) {
      _LibrarySortField.title => 'Title',
      _LibrarySortField.artist => 'Artist',
      _LibrarySortField.album => 'Album',
    };
  }

  String _formatDuration(Duration? duration) {
    if (duration == null) {
      return '--:--';
    }

    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    final minutes = duration.inMinutes;
    return '$minutes:$seconds';
  }

  Widget _glassPanel({required Widget child, double radius = 14}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0x55142A2B),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _artwork(Track track) {
    final artwork = track.artwork;
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: const Color(0xFF28594F),
        borderRadius: BorderRadius.circular(7),
      ),
      clipBehavior: Clip.antiAlias,
      child: artwork == null
          ? const Icon(Icons.album, color: _libraryLime, size: 25)
          : Image.memory(
              artwork,
              fit: BoxFit.cover,
              cacheWidth: 96,
              cacheHeight: 96,
              errorBuilder: (context, error, stackTrace) =>
                  const Icon(Icons.album, color: _libraryLime, size: 25),
            ),
    );
  }

  Widget _trackRow(Track track, int index) {
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: () => widget.onTrackSelected(track),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          children: [
            SizedBox(
              width: 26,
              child: Text(
                '${index + 1}'.padLeft(2, '0'),
                style: const TextStyle(color: Colors.white38, fontSize: 10),
              ),
            ),
            _artwork(track),
            const SizedBox(width: 12),
            Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white54, fontSize: 9),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 4,
              child: Text(
                track.album,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white70, fontSize: 10),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 42,
              child: Text(
                _formatDuration(track.duration),
                textAlign: TextAlign.right,
                style: const TextStyle(color: Colors.white54, fontSize: 10),
              ),
            ),
            IconButton(
              tooltip: 'Add to playlist',
              onPressed: () => widget.onAddTrackToPlaylist(track),
              icon: const Icon(
                Icons.playlist_add,
                color: Colors.white54,
                size: 19,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tracks = _visibleTracks;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.title,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Text(
                '${tracks.length} ${tracks.length == 1 ? 'track' : 'tracks'}',
                style: const TextStyle(color: Colors.white54, fontSize: 10),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _glassPanel(
                  radius: 10,
                  child: TextField(
                    onChanged: (value) => setState(() => _query = value),
                    style: const TextStyle(fontSize: 11),
                    decoration: InputDecoration(
                      hintText: widget.searchHint,
                      hintStyle: const TextStyle(
                        color: Colors.white54,
                        fontSize: 10,
                      ),
                      prefixIcon: Icon(Icons.search, size: 18),
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(vertical: 13),
                    ),
                  ),
                ),
              ),
              if (widget.showSort) ...[
                const SizedBox(width: 10),
                PopupMenuButton<_LibrarySortField>(
                  tooltip: 'Sort library',
                  onSelected: (field) => setState(() => _sortField = field),
                  itemBuilder: (context) => _LibrarySortField.values
                      .map(
                        (field) => PopupMenuItem(
                          value: field,
                          child: Text('Sort by ${_sortLabel(field)}'),
                        ),
                      )
                      .toList(),
                  child: _glassPanel(
                    radius: 10,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.sort, size: 16, color: _libraryLime),
                          const SizedBox(width: 7),
                          Text(
                            _sortLabel(_sortField),
                            style: const TextStyle(fontSize: 10),
                          ),
                          const SizedBox(width: 4),
                          const Icon(Icons.arrow_drop_down, size: 17),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 15),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 4),
            child: Row(
              children: [
                const Expanded(
                  flex: 5,
                  child: Text(
                    'TITLE / ARTIST',
                    style: TextStyle(
                      color: Colors.white38,
                      fontSize: 9,
                      letterSpacing: 1,
                    ),
                  ),
                ),
                const Expanded(
                  flex: 4,
                  child: Text(
                    'ALBUM',
                    style: TextStyle(
                      color: Colors.white38,
                      fontSize: 9,
                      letterSpacing: 1,
                    ),
                  ),
                ),
                const SizedBox(
                  width: 42,
                  child: Icon(
                    Icons.access_time,
                    color: Colors.white38,
                    size: 14,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 5),
          Expanded(
            child: _glassPanel(
              child: tracks.isEmpty
                  ? Center(
                      child: Text(
                        widget.tracks.isEmpty
                            ? widget.emptyMessage
                            : 'No tracks match your search.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 11,
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      itemCount: tracks.length,
                      separatorBuilder: (context, index) => const Divider(
                        height: 1,
                        indent: 48,
                        color: Colors.white10,
                      ),
                      itemBuilder: (context, index) =>
                          _trackRow(tracks[index], index),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
