import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:songnest_mobile/app/providers.dart';
import 'package:songnest_mobile/core/api/music_api_client.dart';
import 'package:songnest_mobile/core/local/local_database.dart';
import 'package:songnest_mobile/core/local/universal_playlist_importer.dart';
import 'package:songnest_mobile/core/models/music_models.dart';
import 'package:songnest_mobile/core/native/android_installer_channel.dart';
import 'package:songnest_mobile/core/storage/prefs_store.dart';
import 'package:songnest_mobile/core/theme/songnest_theme.dart';
import 'package:songnest_mobile/features/account/songnest_backup_service.dart';
import 'package:songnest_mobile/features/account/user_profile.dart';
import 'package:songnest_mobile/features/lyrics/lyrics_panel.dart';
import 'package:songnest_mobile/features/onboarding/onboarding_screen.dart';
import 'package:songnest_mobile/features/player/audio_engine.dart';
import 'package:songnest_mobile/features/player/player_controller.dart';
import 'package:songnest_mobile/features/share/share_card_sheet.dart';
import 'package:songnest_mobile/features/updates/app_update_controller.dart';
import 'package:songnest_mobile/features/updates/updates_service.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('UniversalPlaylistImporter platform detection & parsing', () {
    test('detects YouTube Music, YouTube, Spotify, Deezer, Apple Music, SoundCloud', () {
      expect(
        detectPlaylistPlatform(
          'https://music.youtube.com/playlist?list=PL1234567890abcdef',
        ),
        PlaylistPlatform.youtubeMusic,
      );
      expect(
        detectPlaylistPlatform(
          'https://www.youtube.com/playlist?list=OLAK5uy_k1234567890',
        ),
        PlaylistPlatform.youtube,
      );
      expect(
        detectPlaylistPlatform(
          'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M',
        ),
        PlaylistPlatform.spotify,
      );
      expect(
        detectPlaylistPlatform('https://www.deezer.com/en/playlist/908622995'),
        PlaylistPlatform.deezer,
      );
      expect(
        detectPlaylistPlatform(
          'https://music.apple.com/us/playlist/todays-hits/pl.f4d106fed2bd41149aaacabb233eb5eb',
        ),
        PlaylistPlatform.appleMusic,
      );
      expect(
        detectPlaylistPlatform(
          'https://soundcloud.com/lofi_girl/sets/beats-to-study-to',
        ),
        PlaylistPlatform.soundcloud,
      );
    });

    test('cleans YouTube Music metadata & topic suffixes accurately', () {
      final cleaned = cleanYoutubeTrackMetadata(
        rawTitle: 'Essence (Official Music Video) [HD]',
        rawAuthor: 'Wizkid - Topic',
        durationSeconds: 249,
      );
      expect(cleaned.title, 'Essence');
      expect(cleaned.artist, 'Wizkid');
      expect(cleaned.duration, 249);

      final split = cleanYoutubeTrackMetadata(
        rawTitle: 'Burna Boy - Last Last (Official Audio)',
        rawAuthor: 'Burna Boy Official',
      );
      expect(split.artist, 'Burna Boy');
      expect(split.title, 'Last Last');
    });

    test('parses Apple Music JSON-LD playlist HTML', () {
      const html = '''
        <html><head>
        <script type="application/ld+json">
        {"@type":"MusicPlaylist","name":"Midnight Drive","track":[
          {"name":"Blinding Lights","byArtist":{"name":"The Weeknd"}},
          {"name":"Starboy","byArtist":[{"name":"The Weeknd"}]}
        ]}
        </script>
        </head></html>
      ''';
      final parsed = parseAppleMusicPlaylistHtml(html);
      expect(parsed.name, 'Midnight Drive');
      expect(parsed.tracks.length, 2);
      expect(parsed.tracks.first.title, 'Blinding Lights');
      expect(parsed.tracks.first.artist, 'The Weeknd');
    });

    test('parses SoundCloud hydration playlist HTML', () {
      const html = '''
        <script>window.__sc_hydration = [
          {"hydratable":"playlist","data":{
            "title":"Night Vibes",
            "artwork_url":"https://i1.sndcdn.com/art.jpg",
            "tracks":[
              {"title":"Sunset Chill","duration":185000,"user":{"username":"LoFi Beats"}}
            ]
          }}
        ];</script>
      ''';
      final parsed = parseSoundCloudPlaylistHtml(html);
      expect(parsed.name, 'Night Vibes');
      expect(parsed.tracks.length, 1);
      expect(parsed.tracks.first.artist, 'LoFi Beats');
      expect(parsed.tracks.first.duration, 185);
    });
  });

  group('.songnest offline backup & fresh-reinstall seeder', () {
    test('exports, validates SHA-256 checksum, rejects tamper, and seeds fresh install', () async {
      final tmpDir = await Directory.systemTemp.createTemp('songnest_bak_test_');
      addTearDown(() => tmpDir.delete(recursive: true));

      final db1 = LocalMusicDatabase(
        dbPathOverride: p.join(tmpDir.path, 'install1.db'),
      );
      addTearDown(db1.close);

      SharedPreferences.setMockInitialValues({});
      final prefs1 = PrefsStore(await SharedPreferences.getInstance());

      // Populate install 1
      await prefs1.setUserProfileMap(
        const UserProfile(
          displayName: 'Icedmist',
          handle: '@icedmist',
          bio: 'Afrobeats & Noir vibes',
        ).toJson(),
      );
      await prefs1.setPalette(SongnestPalette.crimsonVelvet);
      await prefs1.setFont(SongnestFont.spaceGrotesk);
      await prefs1.setHideLyricsSyncControls(true);

      final plId = await db1.createPlaylist(
        'Late Night Mix',
        description: 'Auto-pulled from YouTube Music',
        sourceUrl: 'https://music.youtube.com/playlist?list=PLabcdef123456',
        sourcePlatform: 'youtube_music',
      );
      const track = Song(
        id: 'dz-777',
        title: 'Timeless',
        artist: 'The Weeknd',
        album: 'Hurry Up Tomorrow',
        duration: 256,
        coverUrl: 'https://example.com/cover.jpg',
        streamUrl: '',
        deezerId: 777,
      );
      await db1.addTrackToPlaylist(plId, track);
      await db1.restoreLikedRow({
        'key': 'dz:777',
        'title': 'Timeless',
        'artist': 'The Weeknd',
        'album': 'Hurry Up Tomorrow',
        'cover': 'https://example.com/cover.jpg',
        'liked_at': 1700000000,
      });
      await db1.recordPlayHistory(track);
      await db1.setLyricOffset('dz-777', 200);

      // Export .songnest backup
      final backupJson = await SongnestBackupService.exportBackupJson(
        db: db1,
        prefs: prefs1,
      );

      // Tampering must be caught by SHA-256 integrity check
      final tampered = backupJson.replaceFirst('Icedmist', 'Hacker');
      expect(
        () => SongnestBackupService.parseAndValidate(tampered),
        throwsA(isA<FormatException>()),
      );

      // Fresh reinstall (brand new DB + empty SharedPreferences)
      final parsed = SongnestBackupService.parseAndValidate(backupJson);
      expect(parsed.summary.displayName, 'Icedmist');
      expect(parsed.summary.playlistCount, 1);
      expect(parsed.summary.likedCount, 1);
      expect(parsed.summary.paletteLabel, 'Crimson Velvet');
      expect(parsed.summary.fontLabel, 'Grotesk');

      final db2 = LocalMusicDatabase(
        dbPathOverride: p.join(tmpDir.path, 'fresh_reinstall.db'),
      );
      addTearDown(db2.close);
      SharedPreferences.setMockInitialValues({});
      final prefs2 = PrefsStore(await SharedPreferences.getInstance());

      final report = await SongnestBackupService.seedFromBackup(
        parsed,
        db: db2,
        prefs: prefs2,
      );
      expect(report.profileName, 'Icedmist');
      expect(report.playlistsSeeded, 1);
      expect(report.tracksSeeded, 1);
      expect(report.likedSeeded, 1);
      expect(report.offsetsSeeded, 1);

      // Verify seeded state matches original
      final seededProfile = UserProfile.fromJson(prefs2.getUserProfileMap());
      expect(seededProfile.displayName, 'Icedmist');
      expect(seededProfile.handle, '@icedmist');
      expect(prefs2.getPalette(), SongnestPalette.crimsonVelvet);
      expect(prefs2.getFont(), SongnestFont.spaceGrotesk);
      expect(prefs2.getHideLyricsSyncControls(), isTrue);
      expect(prefs2.getOnboardingCompleted(), isTrue);

      final seededPlaylists = await db2.getPlaylists();
      expect(seededPlaylists.length, 1);
      expect(seededPlaylists.first.name, 'Late Night Mix');
      expect(seededPlaylists.first.canAutoSync, isTrue);
      expect(seededPlaylists.first.sourcePlatform, 'youtube_music');
      final seededTracks = await db2.getPlaylistTracks(seededPlaylists.first.id);
      expect(seededTracks.length, 1);
      expect(seededTracks.first.title, 'Timeless');
    });
  });

  group('Palettes, custom fonts, lyrics sync toggle, share card & onboarding', () {
    test('supports 12 palettes and 7 bundled custom fonts cleanly', () {
      expect(SongnestPalette.values.length, 12);
      expect(SongnestFont.values.length, 7);
      for (final p in SongnestPalette.values) {
        for (final f in SongnestFont.values) {
          final dark = SongnestTheme.dark(palette: p, font: f, amoled: true);
          if (f.fontFamily != null) {
            expect(dark.textTheme.bodyMedium?.fontFamily, f.fontFamily);
          } else {
            expect(dark.textTheme.bodyMedium?.fontFamily, isNotEmpty);
          }
        }
      }
    });

    testWidgets('hideLyricsSyncControls hides the ±100ms sync pill in LyricsPanel', (tester) async {
      SharedPreferences.setMockInitialValues({'songnest-hide-lyrics-sync': true});
      final prefs = PrefsStore(await SharedPreferences.getInstance());
      final engine = FakeAudioEngine();
      addTearDown(engine.dispose);

      const song = Song(
        id: 'dz-1',
        title: 'Test Song',
        artist: 'Test Artist',
        album: 'Test Album',
        duration: 180,
        coverUrl: '',
        streamUrl: '',
        deezerId: 1,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            prefsStoreProvider.overrideWithValue(prefs),
            audioEngineProvider.overrideWithValue(engine),
            musicApiProvider.overrideWithValue(
              MusicApiClient(
                baseUrlProvider: () => 'http://127.0.0.1:8787',
                clientFactory: () => MockClient((req) async {
                  return http.Response(
                    jsonEncode({
                      'instrumental': false,
                      'offset_ms': 0,
                      'synced': [
                        {'ms': 1000, 'text': 'Hello world lyrics line'},
                      ],
                    }),
                    200,
                  );
                }),
              ),
            ),
          ],
          child: MaterialApp(
            theme: SongnestTheme.dark(),
            home: const Scaffold(
              body: LyricsPanel(track: song, maxHeight: 260),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Hello world lyrics line'), findsOneWidget);
      expect(find.text('in sync'), findsNothing);
      expect(find.text('100ms'), findsNothing);
    });

    testWidgets('OnboardingScreen renders welcome, restore button, and advances pages', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = PrefsStore(await SharedPreferences.getInstance());
      var finished = false;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [prefsStoreProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            theme: SongnestTheme.dark(),
            home: OnboardingScreen(onFinished: () => finished = true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Welcome to Songnest'), findsOneWidget);
      expect(find.text('Restore .songnest Backup'), findsOneWidget);

      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      expect(finished, isTrue);
      expect(prefs.getOnboardingCompleted(), isTrue);
    });

    testWidgets('ShareLyricsStudioSheet renders branded Songnest watermark card', (tester) async {
      const song = Song(
        id: 'dz-9',
        title: 'Starboy',
        artist: 'The Weeknd',
        album: 'Starboy',
        duration: 230,
        coverUrl: '',
        streamUrl: '',
        deezerId: 9,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: SongnestTheme.dark(),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showShareLyricsSheet(
                    ctx,
                    track: song,
                    lines: const ['House so empty need a centerpiece', 'Twenty racks a table'],
                  ),
                  child: const Text('Open Share'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Share'));
      await tester.pumpAndSettle();

      expect(find.text('SONGNEST'), findsOneWidget);
      expect(find.text('Shared via Songnest'), findsOneWidget);
      expect(find.text('Share PNG'), findsOneWidget);
      expect(find.text('Save PNG'), findsOneWidget);
    });

    test('AppUpdateState prompts only for unskipped newer releases and InstallOutcome tracks progress', () {
      const rel = AppRelease(
        tagName: 'v0.8.0',
        prerelease: false,
        htmlUrl: 'https://github.com/Icedmist/songnest/releases/tag/v0.8.0',
        assets: [
          ReleaseAsset(
            name: 'Songnest-0.8.0-arm64.apk',
            downloadUrl: 'https://example.com/arm64.apk',
            size: 24000000,
          ),
        ],
      );
      const state = AppUpdateState(
        currentVersion: '0.7.0',
        latestRelease: rel,
        hasUpdate: true,
      );
      expect(state.shouldPrompt, isTrue);
      expect(state.copyWith(skippedTag: 'v0.8.0').shouldPrompt, isFalse);
      expect(state.copyWith(promptShownThisSession: true).shouldPrompt, isFalse);

      const downloading = InstallOutcome(
        status: 'downloading',
        progress: 0.45,
        receivedBytes: 10800000,
        totalBytes: 24000000,
      );
      expect(downloading.isInProgress, isTrue);
      expect(downloading.progress, 0.45);
    });
  });
}
