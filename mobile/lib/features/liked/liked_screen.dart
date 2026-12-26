import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/api/music_api_client.dart';
import '../../core/models/music_models.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/song_card.dart';
import '../home/downloader_health_banner.dart';
import '../library/download_queue_controller.dart';
import '../library/music_data_controller.dart';
import '../player/player_controller.dart';
import '../playlists/add_to_playlist_sheet.dart';

/// Spotify-style Noir Liked Songs screen with obsidian-silver hero banner,
/// Shuffle + Platinum circular Play button, and swipeable track list.
class LikedScreen extends ConsumerWidget {
  const LikedScreen({
    super.key,
    required this.topInset,
    required this.bottomInset,
    required this.onPlaySong,
    required this.onAddToQueue,
    this.activeTrackId,
    this.playing = false,
    this.resolvingDz,
  });

  final double topInset;
  final double bottomInset;
  final void Function(Song song) onPlaySong;
  final void Function(Song song) onAddToQueue;
  final String? activeTrackId;
  final bool playing;
  final int? resolvingDz;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final data = ref.watch(musicDataProvider);
    final ctrl = ref.read(musicDataProvider.notifier);
    final playerCtrl = ref.read(playerProvider.notifier);
    final dlMap = ref.watch(downloadQueueProvider);
    final songs = data.likedSongs;

    if (songs.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
        child: const EmptyState(
          icon: LucideIcons.heart,
          variant: EmptyStateVariant.inline,
          title: 'Nothing liked yet',
          body: 'Tap the heart on any song and it lands here.',
        ),
      );
    }

    return RefreshIndicator(
      edgeOffset: topInset,
      color: c.primary,
      backgroundColor: c.card,
      onRefresh: ctrl.refreshLikes,
      child: ListView.builder(
        padding: EdgeInsets.fromLTRB(14, topInset, 14, bottomInset),
        itemCount: songs.length + 2,
        itemBuilder: (context, index) {
          if (index == 0) return const DownloaderHealthBanner();
          if (index == 1) {
            return Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFF450AF5),
                    Color(0xFF2B1C5A),
                    Color(0xFF121212),
                  ],
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Liked Songs',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.6,
                            color: c.foreground,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${songs.length} ${songs.length == 1 ? 'song' : 'songs'}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: c.mutedForeground,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () =>
                        playerCtrl.playTrackList(songs, shuffle: true),
                    tooltip: 'Shuffle liked songs',
                    icon: Icon(
                      Icons.shuffle_rounded,
                      size: 25,
                      color: c.mutedForeground,
                    ),
                  ),
                  const SizedBox(width: 6),
                  SizedBox(
                    width: 50,
                    height: 50,
                    child: FilledButton(
                      onPressed: () =>
                          playerCtrl.playTrackList(songs, shuffle: false),
                      style: FilledButton.styleFrom(
                        backgroundColor: c.primary,
                        foregroundColor: c.primaryForeground,
                        shape: const CircleBorder(),
                        padding: EdgeInsets.zero,
                      ),
                      child: const Icon(Icons.play_arrow_rounded, size: 28),
                    ),
                  ),
                ],
              ),
            );
          }

          final song = songs[index - 2];
          final mapKey = 'liked-${song.id}';
          final dl = dlMap[mapKey] ?? DownloadProgressEntry.idle;
          final dz = dzOf(song);
          final downloaded = data.isDownloaded(song);
          final swipe =
              downloaded ? SwipeLeftKind.like : SwipeLeftKind.download;

          return Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: SongCard(
              key: ValueKey(mapKey),
              song: song,
              downloadableDz: dz,
              liked: data.isLiked(song),
              dl: dl.state,
              dlProgress: dl.progress,
              downloaded: downloaded,
              active: song.id == activeTrackId,
              playing: playing,
              resolving: resolvingDz != null && dz == resolvingDz,
              swipeLeft: swipe,
              onToggleLike: () => ctrl.toggleLike(song),
              onDownload: () {
                if (dz != null) ctrl.downloadSong(dz, mapKey);
              },
              onSwipeLeft: () {
                if (swipe == SwipeLeftKind.like) {
                  ctrl.toggleLike(song);
                } else if (dz != null) {
                  ctrl.downloadSong(dz, mapKey);
                }
              },
              onAddToQueue: () => onAddToQueue(song),
              onAddToPlaylist: () => showAddToPlaylistSheet(context, ref, song),
              onPlay: () => onPlaySong(song),
            ),
          );
        },
      ),
    );
  }
}
