import 'package:flutter/material.dart';

import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/glass_container.dart';

/// Re-openable Songnest user guide explaining playlist auto-pull, branded PNG
/// sharing, lyrics controls, themes/fonts, and `.songnest` offline backups.
class AppGuideScreen extends StatelessWidget {
  const AppGuideScreen({
    super.key,
    required this.topInset,
    required this.bottomInset,
    required this.onReplayOnboarding,
    required this.onOpenAccountCenter,
  });

  final double topInset;
  final double bottomInset;
  final VoidCallback onReplayOnboarding;
  final VoidCallback onOpenAccountCenter;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    const guides = [
      (
        icon: Icons.sync_rounded,
        title: 'Auto-Pull Playlists (YouTube Music, Spotify & More)',
        steps:
            '1. Tap “Auto-Pull Playlist” on Home or the + icon in Library.\n'
            '2. Copy any public playlist link from YouTube Music, YouTube, Spotify, Deezer, Apple Music, or SoundCloud.\n'
            '3. Tap Paste — Songnest auto-detects the platform, matches all tracks, and saves the source link so you can tap Sync anytime to pull new additions.',
      ),
      (
        icon: Icons.image_rounded,
        title: 'Share Lyrics, Playlists & Profile as Branded PNGs',
        steps:
            '• Lyrics PNG: Open Now Playing or Full-Screen Lyrics and tap the Share icon to select up to 5 lyric lines and export a vibrant PNG card stamped with the Songnest logo & watermark.\n'
            '• Playlist PNG: Open any playlist and tap Share to render its mosaic artwork & top tracks card.\n'
            '• Profile PNG: Open Account Center and tap Share PNG to export your listening stats card.',
      ),
      (
        icon: Icons.backup_rounded,
        title: 'Offline Backups & Fresh Reinstall Seeding (.songnest)',
        steps:
            '1. Open Account Center and tap “Save & Share Backup”.\n'
            '2. Keep the .songnest file in Downloads, Google Drive, or Telegram.\n'
            '3. After reinstalling Songnest or switching phones, tap “Restore .songnest Backup” on the welcome screen or in Account Center — Songnest verifies the SHA-256 signature and seeds your name, playlists, liked songs, history, and themes back automatically.',
      ),
      (
        icon: Icons.lyrics_rounded,
        title: 'Lyrics Sync & Clean Mode',
        steps:
            'Tap any synced line to jump straight to that moment in the song. Want an uncluttered lyrics view? Open Settings → toggle “Hide lyrics timing controls” to hide the ±100ms speed/sync bar.',
      ),
      (
        icon: Icons.palette_rounded,
        title: '12 Color Palettes, AMOLED & 7 Custom Fonts',
        steps:
            'Open Settings to switch between Light, Dark, AMOLED pure black, 12 curated color palettes, and 7 offline bundled typefaces (Jakarta, Grotesk, Outfit, Mono, Dot Matrix, Pixel & Default).',
      ),
    ];

    return ListView(
      padding: EdgeInsets.fromLTRB(16, topInset + 10, 16, bottomInset + 24),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: c.primary.withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              const SongnestLogoMark(size: 46),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Songnest Guide',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        color: c.foreground,
                      ),
                    ),
                    Text(
                      'Everything you can do offline & online',
                      style: TextStyle(fontSize: 12.5, color: c.mutedForeground),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        for (final g in guides) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: c.border.withValues(alpha: 0.6)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: c.primary.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(g.icon, size: 19, color: c.primary),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        g.title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: c.foreground,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  g.steps,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: c.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: onOpenAccountCenter,
                style: FilledButton.styleFrom(
                  backgroundColor: c.primary,
                  foregroundColor: c.primaryForeground,
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                icon: const Icon(Icons.person_rounded, size: 18),
                label: const Text('Account Center'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onReplayOnboarding,
                style: OutlinedButton.styleFrom(
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                icon: const Icon(Icons.replay_rounded, size: 18),
                label: const Text('Replay Tour'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
