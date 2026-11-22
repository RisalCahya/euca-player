import 'package:flutter/material.dart';

import '../design_system.dart';
import '../models/music_playlist.dart';
import '../models/track.dart';

const Color _playlistLime = EucaColors.cyan;

enum _PlaylistMenuAction { rename, delete }

class PlaylistView extends StatelessWidget {
  const PlaylistView({
    required this.playlists,
    required this.activePlaylistId,
    required this.onCreatePlaylist,
    required this.onOpenPlaylist,
    required this.onBack,
    required this.onRenamePlaylist,
    required this.onDeletePlaylist,
    required this.onPlayPlaylist,
    required this.onPlayTrack,
    required this.onAddSongs,
    required this.onRemoveTrack,
    this.isLoading = false,
    super.key,
  });

  final bool isLoading;
  final List<MusicPlaylist> playlists;
  final String? activePlaylistId;
  final VoidCallback onCreatePlaylist;
  final ValueChanged<MusicPlaylist> onOpenPlaylist;
  final VoidCallback onBack;
  final ValueChanged<MusicPlaylist> onRenamePlaylist;
  final ValueChanged<MusicPlaylist> onDeletePlaylist;
  final ValueChanged<MusicPlaylist> onPlayPlaylist;
  final void Function(MusicPlaylist playlist, Track track) onPlayTrack;
  final ValueChanged<MusicPlaylist> onAddSongs;
  final void Function(MusicPlaylist playlist, Track track) onRemoveTrack;

  MusicPlaylist? get _activePlaylist {
    for (final playlist in playlists) {
      if (playlist.id == activePlaylistId) {
        return playlist;
      }
    }
    return null;
  }

  Widget _glassPanel({required Widget child, double radius = 14}) {
    return AuroraSurface(
      radius: radius,
      child: Material(color: Colors.transparent, child: child),
    );
  }

  Widget _playlistMenu(MusicPlaylist playlist) {
    return PopupMenuButton<_PlaylistMenuAction>(
      tooltip: 'Playlist options',
      onSelected: (action) {
        if (action == _PlaylistMenuAction.rename) {
          onRenamePlaylist(playlist);
        } else {
          onDeletePlaylist(playlist);
        }
      },
      itemBuilder: (context) => const [
        PopupMenuItem(value: _PlaylistMenuAction.rename, child: Text('Rename')),
        PopupMenuItem(value: _PlaylistMenuAction.delete, child: Text('Delete')),
      ],
      icon: const Icon(Icons.more_vert, size: 19, color: Colors.white60),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 36, height: 36),
    );
  }

  String _formatDuration(Duration? duration) {
    if (duration == null) {
      return '--:--';
    }
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '${duration.inMinutes}:$seconds';
  }

  Widget _trackArtwork(Track track) {
    final artwork = track.artwork;
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: EucaColors.backgroundSoft,
        borderRadius: BorderRadius.circular(7),
      ),
      clipBehavior: Clip.antiAlias,
      child: artwork == null
          ? const Icon(Icons.album, color: _playlistLime, size: 24)
          : Image.memory(
              artwork,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) =>
                  const Icon(Icons.album, color: _playlistLime, size: 24),
            ),
    );
  }

  Widget _overview() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Playlists',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: EucaColors.text,
                ),
              ),
            ),
            FilledButton.icon(
              onPressed: onCreatePlaylist,
              icon: const Icon(Icons.add, size: 17),
              label: const Text('New playlist'),
              style: FilledButton.styleFrom(
                backgroundColor: _playlistLime,
                foregroundColor: Colors.black,
                textStyle: const TextStyle(fontSize: 11),
              ),
            ),
          ],
        ),
        const SizedBox(height: EucaSpace.md),
        Expanded(
          child: _glassPanel(
            child: playlists.isEmpty
                ? Center(
                    child: isLoading
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.hourglass_top_rounded,
                                color: EucaColors.cyan,
                                size: 24,
                              ),
                              const SizedBox(height: EucaSpace.sm),
                              const Text(
                                'Loading playlists...',
                                style: TextStyle(
                                  color: EucaColors.secondaryText,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          )
                        : const Padding(
                            padding: EdgeInsets.all(EucaSpace.md),
                            child: Text(
                              'Create a playlist to organize your music.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: EucaColors.secondaryText,
                                fontSize: 12,
                              ),
                            ),
                          ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(EucaSpace.sm),
                    itemCount: playlists.length,
                    separatorBuilder: (context, index) =>
                        const Divider(height: 1, color: Colors.white10),
                    itemBuilder: (context, index) {
                      final playlist = playlists[index];
                      return InkWell(
                        borderRadius: BorderRadius.circular(EucaRadii.small),
                        onTap: () => onOpenPlaylist(playlist),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: EucaColors.backgroundSoft,
                                  borderRadius: BorderRadius.circular(
                                    EucaRadii.small,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.queue_music,
                                  color: _playlistLime,
                                ),
                              ),
                              const SizedBox(width: EucaSpace.sm),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      playlist.name,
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
                                      '${playlist.tracks.length} '
                                      '${playlist.tracks.length == 1 ? 'song' : 'songs'}',
                                      style: const TextStyle(
                                        color: EucaColors.secondaryText,
                                        fontSize: 10,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Play playlist',
                                onPressed: playlist.tracks.isEmpty
                                    ? null
                                    : () => onPlayPlaylist(playlist),
                                icon: const Icon(
                                  Icons.play_circle_outline_rounded,
                                  color: _playlistLime,
                                ),
                                constraints: const BoxConstraints.tightFor(
                                  width: 36,
                                  height: 36,
                                ),
                                padding: EdgeInsets.zero,
                              ),
                              _playlistMenu(playlist),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _playlistDetails(MusicPlaylist playlist) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Back to playlists',
              onPressed: onBack,
              icon: const Icon(Icons.arrow_back, size: 19),
              constraints: const BoxConstraints.tightFor(width: 36, height: 36),
              padding: EdgeInsets.zero,
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    playlist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${playlist.tracks.length} '
                    '${playlist.tracks.length == 1 ? 'song' : 'songs'}',
                    style: const TextStyle(
                      color: EucaColors.secondaryText,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Play playlist',
              onPressed: playlist.tracks.isEmpty
                  ? null
                  : () => onPlayPlaylist(playlist),
              icon: const Icon(Icons.play_circle, color: _playlistLime),
              constraints: const BoxConstraints.tightFor(width: 36, height: 36),
              padding: EdgeInsets.zero,
            ),
            IconButton(
              tooltip: 'Add songs from library',
              onPressed: () => onAddSongs(playlist),
              icon: const Icon(Icons.playlist_add, color: Colors.white70),
              constraints: const BoxConstraints.tightFor(width: 36, height: 36),
              padding: EdgeInsets.zero,
            ),
            _playlistMenu(playlist),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: _glassPanel(
            child: playlist.tracks.isEmpty
                ? const Center(
                    child: Text(
                      'This playlist is empty. Add songs from Music Library.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white54, fontSize: 11),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    itemCount: playlist.tracks.length,
                    separatorBuilder: (context, index) => const Divider(
                      height: 1,
                      indent: 58,
                      color: Colors.white10,
                    ),
                    itemBuilder: (context, index) {
                      final track = playlist.tracks[index];
                      return LayoutBuilder(
                        builder: (context, constraints) {
                          final compact = constraints.maxWidth < 570;
                          return InkWell(
                            onTap: () => onPlayTrack(playlist, track),
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: compact ? 6 : 12,
                                vertical: 8,
                              ),
                              child: Row(
                                children: [
                                  if (!compact)
                                    SizedBox(
                                      width: 28,
                                      child: Text(
                                        '${index + 1}'.padLeft(2, '0'),
                                        style: const TextStyle(
                                          color: EucaColors.subduedText,
                                          fontSize: 10,
                                        ),
                                      ),
                                    ),
                                  _trackArtwork(track),
                                  SizedBox(width: compact ? 8 : 12),
                                  Expanded(
                                    flex: compact ? 1 : 5,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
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
                                    width: 42,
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
                                    tooltip: 'Remove from playlist',
                                    onPressed: () =>
                                        onRemoveTrack(playlist, track),
                                    constraints: const BoxConstraints.tightFor(
                                      width: 32,
                                      height: 36,
                                    ),
                                    padding: EdgeInsets.zero,
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(
                                      Icons.remove_circle_outline,
                                      color: EucaColors.secondaryText,
                                      size: 18,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final playlist = _activePlaylist;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: playlist == null ? _overview() : _playlistDetails(playlist),
    );
  }
}
