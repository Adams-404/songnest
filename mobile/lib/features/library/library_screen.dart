import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/navigation_controller.dart';
import '../../app/providers.dart';
import '../../core/models/music_models.dart';
import '../../core/storage/prefs_store.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/playful_motion.dart';
import '../../shared/widgets/playlist_mosaic.dart';
import '../../shared/widgets/skeleton_card.dart';
import '../../shared/widgets/song_artwork.dart';
import '../../shared/widgets/song_card.dart';
import '../home/downloader_health_banner.dart';
import '../library/download_queue_controller.dart';
import '../library/music_data_controller.dart';
import '../playlists/add_to_playlist_sheet.dart';
import '../playlists/playlists_controller.dart';
import '../playlists/spotify_import_sheet.dart';

enum _LibraryFilter { all, playlists, downloaded }
enum _LibrarySort { recent, title, artist }

/// Spotify-style unified Your Library hub:
/// - Filter pills (All, Playlists, Downloaded)
/// - Sort bar (Recents / Title / Artist) + List / Grid view toggle
/// - Pinned Liked Songs entry
/// - Custom Offline Playlists with 2×2 cover mosaics
/// - Downloaded Tracks with swipe-left Delete + 6s Undo toast
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({
    super.key,
    required this.topInset,
    required this.bottomInset,
    required this.onPlaySong,
    required this.onAddToQueue,
    this.activeTrackId,
    this.playing = false,
  });

  final double topInset;
  final double bottomInset;
  final void Function(Song song) onPlaySong;
  final void Function(Song song) onAddToQueue;
  final String? activeTrackId;
  final bool playing;

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  _LibraryFilter _filter = _LibraryFilter.all;
  _LibrarySort _sort = _LibrarySort.recent;
  bool _gridMode = false;

  void _cycleSort() {
    setState(() {
      _sort = switch (_sort) {
        _LibrarySort.recent => _LibrarySort.title,
        _LibrarySort.title => _LibrarySort.artist,
        _LibrarySort.artist => _LibrarySort.recent,
      };
    });
  }

  String get _sortLabel => switch (_sort) {
        _LibrarySort.recent => 'Recents',
        _LibrarySort.title => 'Alphabetical',
        _LibrarySort.artist => 'Artist',
      };

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final data = ref.watch(musicDataProvider);
    final playlists = ref.watch(playlistsProvider).userPlaylists;
    final mode = ref.watch(backendModeProvider);
    final ctrl = ref.read(musicDataProvider.notifier);
    final navCtrl = ref.read(navigationProvider.notifier);
    final dlMap = ref.watch(downloadQueueProvider);

    final visible = List<Song>.from(data.visibleLibrary);
    if (_sort == _LibrarySort.title) {
      visible.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    } else if (_sort == _LibrarySort.artist) {
      visible.sort((a, b) => a.artist.toLowerCase().compareTo(b.artist.toLowerCase()));
    }

    final sortedPlaylists = List<UserPlaylist>.from(playlists);
    if (_sort == _LibrarySort.title) {
      sortedPlaylists
          .sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }

    if (data.loading) {
      return ListView(
        padding: EdgeInsets.fromLTRB(14, widget.topInset, 14, widget.bottomInset),
        children: const [
          SkeletonCard(),
          SizedBox(height: 10),
          SkeletonCard(),
        ],
      );
    }

    if (mode == BackendMode.customServer &&
        data.loadError != null &&
        visible.isEmpty &&
        sortedPlaylists.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(top: widget.topInset, bottom: widget.bottomInset),
        child: OfflineState(
          title: "Can't reach custom server",
          body: 'Your configured server is not responding.',
          detail: data.loadError,
          onRetry: () {
            ref.read(serverHealthProvider.notifier).boot();
            ctrl.refreshLibrary();
          },
          secondaryLabel: 'Switch to On-Device',
          onSecondary: () => ref
              .read(backendModeProvider.notifier)
              .setMode(BackendMode.standalone),
        ),
      );
    }

    final showPlaylists =
        _filter == _LibraryFilter.all || _filter == _LibraryFilter.playlists;
    final showDownloaded =
        _filter == _LibraryFilter.all || _filter == _LibraryFilter.downloaded;

    return RefreshIndicator(
      edgeOffset: widget.topInset,
      color: c.primary,
      backgroundColor: c.card,
      onRefresh: () async {
        await Future.wait([
          ctrl.refreshLibrary(),
          ref.read(playlistsProvider.notifier).loadInitial(),
        ]);
      },
      child: ListView(
        padding: EdgeInsets.fromLTRB(14, widget.topInset, 14, widget.bottomInset),
        children: [
          const DownloaderHealthBanner(),

          // Filter pills (All / Playlists / Downloaded) + Quick Liked pill
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final item in const [
                  (_LibraryFilter.all, 'All'),
                  (_LibraryFilter.playlists, 'Playlists'),
                  (_LibraryFilter.downloaded, 'Downloaded'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: BouncyTap(
                      haptic: true,
                      onTap: () => setState(() => _filter = item.$1),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 15,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: _filter == item.$1 ? c.primary : c.muted,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          item.$2,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: _filter == item.$1
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: _filter == item.$1
                                ? c.primaryForeground
                                : c.foreground,
                          ),
                        ),
                      ),
                    ),
                  ),
                BouncyTap(
                  haptic: true,
                  onTap: () => navCtrl.go(AppPage.liked),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: c.muted,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    alignment: Alignment.center,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.favorite_rounded,
                          size: 13,
                          color: c.primary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Liked (${data.likedRows.length})',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: c.foreground,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),

          // Sort & View toggle bar
          Row(
            children: [
              TextButton.icon(
                onPressed: _cycleSort,
                style: TextButton.styleFrom(
                  foregroundColor: c.foreground,
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.swap_vert_rounded, size: 20),
                label: Text(
                  _sortLabel,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Spacer(),
              IconButton(
                onPressed: () => setState(() => _gridMode = !_gridMode),
                tooltip: _gridMode ? 'List view' : 'Grid view',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  _gridMode
                      ? Icons.view_list_rounded
                      : Icons.grid_view_rounded,
                  size: 22,
                  color: c.mutedForeground,
                ),
              ),
            ],
          ),

          const SizedBox(height: 6),

          // Pinned Liked Songs + User Playlists
          if (showPlaylists) ...[
            if (_gridMode)
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.78,
                children: [
                  _LibraryGridTile(
                    title: 'Liked Songs',
                    subtitle: 'Pinned · ${data.likedRows.length} songs',
                    artwork: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            c.primary.withValues(alpha: 0.92),
                            c.muted,
                          ],
                        ),
                      ),
                      child: Icon(
                        Icons.favorite_rounded,
                        size: 38,
                        color: c.primaryForeground,
                      ),
                    ),
                    onTap: () => navCtrl.go(AppPage.liked),
                  ),
                  for (final pl in sortedPlaylists)
                    _LibraryGridTile(
                      title: pl.name,
                      subtitle: 'Playlist · ${pl.trackCount} songs',
                      artwork: LayoutBuilder(
                        builder: (_, box) => PlaylistMosaic(
                          covers: pl.covers,
                          size: box.maxWidth,
                          borderRadius: 6,
                        ),
                      ),
                      onTap: () => navCtrl.openLocalPlaylist(pl.id),
                    ),
                ],
              )
            else ...[
              _LibraryListRow(
                title: 'Liked Songs',
                subtitle: 'Playlist · ${data.likedRows.length} songs',
                pinned: true,
                leading: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFF450AF5),
                        Color(0xFF8E8EE5),
                        Color(0xFFC4EFD9),
                      ],
                    ),
                  ),
                  child: const Icon(
                    Icons.favorite_rounded,
                    size: 26,
                    color: Colors.white,
                  ),
                ),
                onTap: () => navCtrl.go(AppPage.liked),
              ),
              for (final pl in sortedPlaylists)
                _LibraryListRow(
                  title: pl.name,
                  subtitle:
                      'Playlist · ${pl.trackCount} ${pl.trackCount == 1 ? 'song' : 'songs'}',
                  leading: PlaylistMosaic(
                    covers: pl.covers,
                    size: 64,
                    borderRadius: 4,
                  ),
                  onTap: () => navCtrl.openLocalPlaylist(pl.id),
                ),
              // Quick action row to Import Spotify playlist
              _LibraryListRow(
                title: 'Import from Spotify',
                subtitle: 'Paste a public link or CSV (up to 5,000 tracks)',
                leading: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: c.muted,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Icon(Icons.link_rounded, size: 28, color: c.primary),
                ),
                onTap: () async {
                  final id = await showSpotifyImportSheet(context, ref);
                  if (id != null && id > 0) navCtrl.openLocalPlaylist(id);
                },
              ),
            ],
          ],

          // Downloaded tracks section
          if (showDownloaded) ...[
            if (showPlaylists) const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Text(
                    'Downloaded (${visible.length})',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      color: c.foreground,
                    ),
                  ),
                ],
              ),
            ),
            if (visible.isEmpty)
              const EmptyState(
                icon: LucideIcons.library,
                variant: EmptyStateVariant.inline,
                title: 'No downloads yet',
                body:
                    'Pick any song on Home or Search, then tap ⋯ → Download to keep it offline.',
              )
            else if (_gridMode)
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: visible.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.78,
                ),
                itemBuilder: (context, index) {
                  final song = visible[index];
                  return _LibraryGridTile(
                    title: song.title,
                    subtitle: song.artist,
                    artwork: SongArtwork(
                      url: song.coverUrl,
                      borderRadius: 6,
                    ),
                    onTap: () => widget.onPlaySong(song),
                  );
                },
              )
            else
              for (final song in visible)
                Builder(
                  builder: (context) {
                    final mapKey = 'lib-${song.id}';
                    final dl = dlMap[mapKey] ?? DownloadProgressEntry.idle;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: SongCard(
                        key: ValueKey(mapKey),
                        song: song,
                        downloadableDz: null,
                        liked: data.isLiked(song),
                        dl: dl.state,
                        dlProgress: dl.progress,
                        downloaded: true,
                        active: song.id == widget.activeTrackId,
                        playing: widget.playing,
                        swipeLeft: SwipeLeftKind.delete,
                        onToggleLike: () => ctrl.toggleLike(song),
                        onDownload: () {},
                        onDelete: () => ctrl.deleteSong(song),
                        onSwipeLeft: () => ctrl.deleteSong(song),
                        onAddToQueue: () => widget.onAddToQueue(song),
                        onAddToPlaylist: () =>
                            showAddToPlaylistSheet(context, ref, song),
                        onPlay: () => widget.onPlaySong(song),
                      ),
                    );
                  },
                ),
          ],
        ],
      ),
    );
  }
}

class _LibraryListRow extends StatelessWidget {
  const _LibraryListRow({
    required this.title,
    required this.subtitle,
    required this.leading,
    required this.onTap,
    this.pinned = false,
  });

  final String title;
  final String subtitle;
  final Widget leading;
  final VoidCallback onTap;
  final bool pinned;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: c.foreground,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      if (pinned)
                        Padding(
                          padding: const EdgeInsets.only(right: 5),
                          child: Icon(
                            Icons.push_pin_rounded,
                            size: 15,
                            color: c.primary,
                          ),
                        ),
                      Expanded(
                        child: Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w400,
                            color: c.mutedForeground,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LibraryGridTile extends StatelessWidget {
  const _LibraryGridTile({
    required this.title,
    required this.subtitle,
    required this.artwork,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final Widget artwork;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return BouncyTap(
      haptic: true,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(aspectRatio: 1, child: artwork),
          const SizedBox(height: 7),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: c.foreground,
            ),
          ),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: c.mutedForeground,
            ),
          ),
        ],
      ),
    );
  }
}
