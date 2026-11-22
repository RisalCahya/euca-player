import 'package:flutter/material.dart';

import '../design_system.dart';
import '../models/track.dart';

const Color _libraryLime = EucaColors.cyan;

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
    return AuroraSurface(
      radius: radius,
      child: Material(color: Colors.transparent, child: child),
    );
  }

  Widget _artwork(Track track) {
    final artwork = track.artwork;
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: EucaColors.backgroundSoft,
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
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 570;
        return InkWell(
          borderRadius: BorderRadius.circular(EucaRadii.small),
          onTap: () => widget.onTrackSelected(track),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 6 : 10,
              vertical: compact ? 7 : 8,
            ),
            child: Row(
              children: [
                if (!compact)
                  SizedBox(
                    width: 26,
                    child: Text(
                      '${index + 1}'.padLeft(2, '0'),
                      style: const TextStyle(
                        color: EucaColors.subduedText,
                        fontSize: 10,
                      ),
                    ),
                  ),
                _artwork(track),
                SizedBox(width: compact ? 8 : 12),
                Expanded(
                  flex: compact ? 1 : 5,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: EucaColors.text,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        compact
                            ? '${track.artist} · ${track.album}'
                            : track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: EucaColors.secondaryText,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!compact) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 4,
                    child: Text(
                      track.album,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: EucaColors.secondaryText,
                        fontSize: 10,
                      ),
                    ),
                  ),
                ],
                SizedBox(
                  width: compact ? 38 : 42,
                  child: Text(
                    _formatDuration(track.duration),
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      color: EucaColors.subduedText,
                      fontSize: 10,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Add to playlist',
                  onPressed: () => widget.onAddTrackToPlaylist(track),
                  constraints: compact
                      ? const BoxConstraints.tightFor(width: 32, height: 36)
                      : null,
                  padding: compact ? EdgeInsets.zero : null,
                  visualDensity: compact ? VisualDensity.compact : null,
                  icon: const Icon(
                    Icons.playlist_add_rounded,
                    color: EucaColors.secondaryText,
                    size: 19,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final tracks = _visibleTracks;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 570;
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
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  Text(
                    '${tracks.length} ${tracks.length == 1 ? 'track' : 'tracks'}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
              const SizedBox(height: EucaSpace.md),
              Row(
                children: [
                  Expanded(
                    child: _glassPanel(
                      radius: EucaRadii.small,
                      child: TextField(
                        onChanged: (value) => setState(() => _query = value),
                        style: const TextStyle(fontSize: 12),
                        decoration: InputDecoration(
                          hintText: widget.searchHint,
                          hintStyle: const TextStyle(
                            color: EucaColors.subduedText,
                            fontSize: 10,
                          ),
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            size: 18,
                            color: EucaColors.cyan,
                          ),
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 13,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (widget.showSort) ...[
                    const SizedBox(width: EucaSpace.sm),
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
                        radius: EucaRadii.small,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.sort_rounded,
                                size: 16,
                                color: _libraryLime,
                              ),
                              if (!compact) ...[
                                const SizedBox(width: 7),
                                Text(
                                  _sortLabel(_sortField),
                                  style: const TextStyle(fontSize: 10),
                                ),
                              ],
                              const Icon(Icons.arrow_drop_down, size: 17),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (!compact) ...[
                const SizedBox(height: EucaSpace.sm),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 48, vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 5,
                        child: Text(
                          'TITLE / ARTIST',
                          style: TextStyle(
                            color: EucaColors.subduedText,
                            fontSize: 9,
                            letterSpacing: 1,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 4,
                        child: Text(
                          'ALBUM',
                          style: TextStyle(
                            color: EucaColors.subduedText,
                            fontSize: 9,
                            letterSpacing: 1,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 42,
                        child: Icon(
                          Icons.access_time,
                          color: EucaColors.subduedText,
                          size: 14,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: EucaSpace.xs),
              Expanded(
                child: _glassPanel(
                  child: tracks.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(EucaSpace.md),
                            child: Text(
                              widget.tracks.isEmpty
                                  ? widget.emptyMessage
                                  : 'No tracks match your search.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: EucaColors.secondaryText,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          itemCount: tracks.length,
                          separatorBuilder: (context, index) => const Divider(
                            height: 1,
                            indent: 48,
                            color: EucaColors.border,
                          ),
                          itemBuilder: (context, index) =>
                              _trackRow(tracks[index], index),
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
