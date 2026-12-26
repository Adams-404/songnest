import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/navigation_controller.dart';
import '../../app/providers.dart';
import '../../app/toast_controller.dart';
import '../../core/api/music_backend.dart';
import '../../core/models/music_models.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/playful_motion.dart';
import '../../shared/widgets/skeleton_card.dart';
import '../../shared/widgets/song_artwork.dart';
import '../../shared/widgets/song_card.dart';
import '../library/download_queue_controller.dart';
import '../library/music_data_controller.dart';
import '../playlists/add_to_playlist_sheet.dart';

/// Dedicated Album detail screen with blurred artwork backdrop, Play All,
/// Shuffle, Download Album, artist link, and full tracklist.
class AlbumDetailScreen extends ConsumerStatefulWidget {
  const AlbumDetailScreen({
    super.key,
    required this.album,
    required this.topInset,
    required this.bottomInset,
    required this.onPlayTracks,
    required this.onPlaySong,
    required this.onAddToQueue,
    this.activeTrackId,
    this.playing = false,
    this.resolvingDz,
  });

  final AlbumSummary album;
  final double topInset;
  final double bottomInset;
  final void Function(List<Song> tracks, {bool shuffle}) onPlayTracks;
  final void Function(Song song) onPlaySong;
  final void Function(Song song) onAddToQueue;
  final String? activeTrackId;
  final bool playing;
  final int? resolvingDz;

  @override
  ConsumerState<AlbumDetailScreen> createState() => _AlbumDetailScreenState();
}

class _AlbumDetailScreenState extends ConsumerState<AlbumDetailScreen> {
  AlbumSummary? _fullAlbum;
  List<SearchHit> _tracks = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AlbumDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.album.id != widget.album.id) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail =
          await ref.read(deezerClientProvider).fetchAlbumDetail(widget.album.id);
      if (!mounted) return;
      setState(() {
        _fullAlbum = detail.album;
        _tracks = detail.tracks;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = friendlyNetworkError(e);
      });
    }
  }

  void _downloadAlbum() {
    final data = ref.read(musicDataProvider);
    final dataCtrl = ref.read(musicDataProvider.notifier);
    var queued = 0;
    for (final hit in _tracks) {
      final song = hit.toSong();
      if (!data.isDownloaded(song)) {
        queued++;
        unawaited(dataCtrl.downloadSong(hit.dz, 'alb-dz:${hit.dz}'));
      }
    }
    ref.read(toastProvider.notifier).show(
          queued == 0
              ? 'Album is already downloaded'
              : 'Queued $queued tracks for download',
        );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final album = _fullAlbum ?? widget.album;
    final data = ref.watch(musicDataProvider);
    final dataCtrl = ref.read(musicDataProvider.notifier);
    final dlMap = ref.watch(downloadQueueProvider);

    if (_error != null && _tracks.isEmpty && !_loading) {
      return Padding(
        padding: EdgeInsets.only(top: widget.topInset, bottom: widget.bottomInset),
        child: OfflineState(detail: _error, onRetry: _load),
      );
    }

    final navCtrl = ref.read(navigationProvider.notifier);

    return RefreshIndicator(
      edgeOffset: widget.topInset + 56,
      color: c.primary,
      backgroundColor: c.card,
      onRefresh: _load,
      child: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: 284,
            backgroundColor: c.background,
            surfaceTintColor: Colors.transparent,
            leading: IconButton(
              onPressed: navCtrl.back,
              tooltip: 'Back',
              icon: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.42),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.arrow_back_rounded,
                  size: 22,
                  color: c.foreground,
                ),
              ),
            ),
            actions: [
              IconButton(
                onPressed: navCtrl.openSettings,
                tooltip: 'Settings',
                icon: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.42),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.settings_rounded,
                    size: 21,
                    color: c.foreground,
                  ),
                ),
              ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              collapseMode: CollapseMode.parallax,
              background: Stack(
                fit: StackFit.expand,
                children: [
                  if (album.coverUrl.isNotEmpty)
                    ImageFiltered(
                      imageFilter: ImageFilter.blur(sigmaX: 38, sigmaY: 38),
                      child: Opacity(
                        opacity: 0.42,
                        child: SongArtworkImage(url: album.coverUrl),
                      ),
                    ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          c.primary.withValues(alpha: 0.42),
                          c.background.withValues(alpha: 0.72),
                          c.background,
                        ],
                        stops: const [0.0, 0.65, 1.0],
                      ),
                    ),
                  ),
                  SafeArea(
                    bottom: false,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 26),
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: c.accent.withValues(alpha: 0.35),
                              width: 1.2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.55),
                                blurRadius: 26,
                                offset: const Offset(0, 12),
                              ),
                            ],
                          ),
                          child: SongArtwork(
                            url: album.coverUrl,
                            width: 200,
                            height: 200,
                            borderRadius: 10.5,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(14, 6, 14, widget.bottomInset),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      album.title,
                      style: TextStyle(
                        fontSize: 25,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.6,
                        color: c.foreground,
                      ),
                    ),
                    const SizedBox(height: 6),
                    GestureDetector(
                      onTap: album.artistId != null
                          ? () => navCtrl.openArtist(
                                ArtistSummary(
                                  id: album.artistId!,
                                  name: album.artist,
                                  pictureUrl: '',
                                ),
                              )
                          : null,
                      child: Text(
                        '${album.artist}${album.releaseDate.isNotEmpty ? ' · Album · ${album.releaseDate.split('-').first}' : ' · Album'}',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: album.artistId != null
                              ? c.accent
                              : c.mutedForeground,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        if (_tracks.isNotEmpty)
                          IconButton(
                            onPressed: _downloadAlbum,
                            tooltip: 'Download album',
                            icon: Icon(
                              Icons.download_for_offline_rounded,
                              size: 26,
                              color: c.mutedForeground,
                            ),
                          ),
                        const Spacer(),
                        BouncyTap(
                          haptic: true,
                          onTap: _tracks.isEmpty
                              ? null
                              : () => widget.onPlayTracks(
                                    _tracks.map((h) => h.toSong()).toList(),
                                    shuffle: true,
                                  ),
                          child: IconButton(
                            onPressed: _tracks.isEmpty
                                ? null
                                : () => widget.onPlayTracks(
                                      _tracks.map((h) => h.toSong()).toList(),
                                      shuffle: true,
                                    ),
                            tooltip: 'Shuffle album',
                            icon: Icon(
                              Icons.shuffle_rounded,
                              size: 26,
                              color: c.mutedForeground,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        BouncyTap(
                          haptic: true,
                          onTap: _tracks.isEmpty
                              ? null
                              : () => widget.onPlayTracks(
                                    _tracks.map((h) => h.toSong()).toList(),
                                    shuffle: false,
                                  ),
                          child: SizedBox(
                            width: 54,
                            height: 54,
                            child: FilledButton(
                              onPressed: _tracks.isEmpty
                                  ? null
                                  : () => widget.onPlayTracks(
                                        _tracks.map((h) => h.toSong()).toList(),
                                        shuffle: false,
                                      ),
                              style: FilledButton.styleFrom(
                                backgroundColor: c.primary,
                                foregroundColor: c.primaryForeground,
                                shape: const CircleBorder(),
                                padding: EdgeInsets.zero,
                              ),
                              child: const Icon(
                                Icons.play_arrow_rounded,
                                size: 32,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              const SizedBox(height: 20),
              if (_loading) ...[
                const SkeletonCard(),
                const SizedBox(height: 10),
                const SkeletonCard(),
              ] else
                for (final hit in _tracks)
                  Builder(
                    builder: (context) {
                      final song = hit.toSong();
                      final mapKey = 'alb-dz:${hit.dz}';
                      final dl = dlMap[mapKey] ?? DownloadProgressEntry.idle;
                      final downloaded = data.isDownloaded(song);
                      final swipe = downloaded
                          ? SwipeLeftKind.like
                          : SwipeLeftKind.download;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: SongCard(
                          key: ValueKey(mapKey),
                          song: song,
                          downloadableDz: hit.dz,
                          liked: data.isLiked(song),
                          dl: dl.state,
                          dlProgress: dl.progress,
                          downloaded: downloaded,
                          active: song.id == widget.activeTrackId,
                          playing: widget.playing,
                          resolving: widget.resolvingDz != null &&
                              widget.resolvingDz == hit.dz,
                          swipeLeft: swipe,
                          onToggleLike: () => dataCtrl.toggleLike(song),
                          onDownload: () => dataCtrl.downloadSong(hit.dz, mapKey),
                          onSwipeLeft: () => swipe == SwipeLeftKind.like
                              ? dataCtrl.toggleLike(song)
                              : dataCtrl.downloadSong(hit.dz, mapKey),
                          onAddToQueue: () => widget.onAddToQueue(song),
                          onAddToPlaylist: () =>
                              showAddToPlaylistSheet(context, ref, song),
                          onPlay: () => widget.onPlaySong(song),
                        ),
                      );
                    },
                  ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}
