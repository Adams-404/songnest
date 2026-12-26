import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/local/local_database.dart';
import '../../core/models/music_models.dart';
import '../../core/storage/prefs_store.dart';
import '../../core/theme/songnest_theme.dart';
import '../widgets/widget_models.dart';
import 'user_profile.dart';

/// Versioned magic format identifier for Songnest offline portable backups.
const String kSongnestBackupFormat = 'songnest-backup-v1';
const int kSongnestBackupSchemaVersion = 1;

class SongnestBackupSummary {
  const SongnestBackupSummary({
    required this.displayName,
    required this.handle,
    required this.playlistCount,
    required this.playlistTrackCount,
    required this.likedCount,
    required this.historyCount,
    required this.lyricsOffsetCount,
    required this.exportedAt,
    required this.paletteLabel,
    required this.fontLabel,
  });

  final String displayName;
  final String handle;
  final int playlistCount;
  final int playlistTrackCount;
  final int likedCount;
  final int historyCount;
  final int lyricsOffsetCount;
  final DateTime exportedAt;
  final String paletteLabel;
  final String fontLabel;
}

class ParsedSongnestBackup {
  const ParsedSongnestBackup({
    required this.payload,
    required this.summary,
    required this.checksum,
  });

  final Map<String, dynamic> payload;
  final SongnestBackupSummary summary;
  final String checksum;
}

class BackupRestoreReport {
  const BackupRestoreReport({
    required this.profileName,
    required this.playlistsSeeded,
    required this.tracksSeeded,
    required this.likedSeeded,
    required this.historySeeded,
    required this.offsetsSeeded,
  });

  final String profileName;
  final int playlistsSeeded;
  final int tracksSeeded;
  final int likedSeeded;
  final int historySeeded;
  final int offsetsSeeded;
}

/// Portable `.songnest` offline backup & fresh-reinstall data seeder.
///
/// Packages the user's profile (name, handle, bio, avatar), custom & imported
/// playlists (with source URLs and all tracks), liked songs, listening history,
/// lyrics sync offsets, search history, and visual preferences with a SHA-256
/// integrity checksum. Any freshly reinstalled copy of Songnest recognizes
/// the file automatically and seeds everything back into SQLite + PrefsStore.
class SongnestBackupService {
  static String _computeChecksum(Map<String, dynamic> payload) {
    final canonical = jsonEncode(payload);
    return sha256.convert(utf8.encode(canonical)).toString();
  }

  /// Generates the full `.songnest` JSON string for the current local state.
  static Future<String> exportBackupJson({
    required LocalMusicDatabase db,
    required PrefsStore prefs,
  }) async {
    final profile = UserProfile.fromJson(prefs.getUserProfileMap());
    final playlists = await db.getPlaylists();
    final playlistEntries = <Map<String, dynamic>>[];
    for (final pl in playlists) {
      final tracks = await db.getPlaylistTracks(pl.id);
      playlistEntries.add({
        'name': pl.name,
        'description': pl.description,
        'source_url': pl.sourceUrl,
        'source_platform': pl.sourcePlatform,
        'tracks': tracks
            .map((t) => {
                  'id': t.id,
                  'deezer_id': t.deezerId ?? 0,
                  'title': t.title,
                  'artist': t.artist,
                  'album': t.album,
                  'duration': t.duration,
                  'cover_url': t.coverUrl,
                })
            .toList(),
      });
    }

    final likedRows = await db.getAllLikedRaw();
    final historyRows = await db.getAllPlayHistoryRaw(limit: 200);
    final lyricOffsetRows = await db.getAllLyricsOffsetsRaw();

    final payload = <String, dynamic>{
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'profile': profile.toJson(),
      'preferences': {
        'theme_mode': switch (prefs.getThemeMode()) {
          ThemeMode.light => 'light',
          ThemeMode.system => 'system',
          ThemeMode.dark => 'dark',
        },
        'amoled_mode': prefs.getAmoledMode(),
        'palette': prefs.getPalette().storageKey,
        'font': prefs.getFont().storageKey,
        'dynamic_artwork': prefs.getDynamicArtworkAccent(),
        'playful_motion': prefs.getPlayfulMotion(),
        'autoplay_radio': prefs.getAutoplayRadio(),
        'hide_lyrics_sync': prefs.getHideLyricsSyncControls(),
        'search_history': prefs.getSearchHistory(),
        'home_widget': prefs.getHomeWidgetConfig().toJson(),
      },
      'playlists': playlistEntries,
      'liked': likedRows,
      'play_history': historyRows,
      'lyrics_offsets': lyricOffsetRows,
    };

    final envelope = <String, dynamic>{
      'format': kSongnestBackupFormat,
      'version': kSongnestBackupSchemaVersion,
      'app': 'Songnest',
      'checksum': _computeChecksum(payload),
      'payload': payload,
    };

    return const JsonEncoder.withIndent('  ').convert(envelope);
  }

  /// Writes the `.songnest` backup file to a user-accessible folder (Downloads
  /// if available, else Documents) and returns the saved `File`.
  static Future<File> saveBackupToFile({
    required LocalMusicDatabase db,
    required PrefsStore prefs,
  }) async {
    final content = await exportBackupJson(db: db, prefs: prefs);
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
    final fileName = 'songnest_backup_$stamp.songnest';

    Directory targetDir;
    try {
      final downloads = await getDownloadsDirectory();
      if (downloads != null && await downloads.exists()) {
        targetDir = Directory(p.join(downloads.path, 'Songnest'));
      } else {
        final docs = await getApplicationDocumentsDirectory();
        targetDir = Directory(p.join(docs.path, 'Backups'));
      }
    } catch (_) {
      final docs = await getApplicationDocumentsDirectory();
      targetDir = Directory(p.join(docs.path, 'Backups'));
    }

    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }
    final file = File(p.join(targetDir.path, fileName));
    await file.writeAsString(content);
    return file;
  }

  /// Auto-recognizes and validates any `.songnest` (or exported JSON) backup
  /// string, verifying format magic header and SHA-256 integrity hash.
  static ParsedSongnestBackup parseAndValidate(String rawContent) {
    final trimmed = rawContent.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Backup file is empty.');
    }
    final dynamic decoded;
    try {
      decoded = jsonDecode(trimmed);
    } catch (_) {
      throw const FormatException(
        'This file is not a recognized Songnest backup.',
      );
    }
    if (decoded is! Map<String, dynamic> ||
        decoded['format'] != kSongnestBackupFormat) {
      throw const FormatException(
        'Unrecognized backup format. Please choose a valid .songnest backup file.',
      );
    }
    final payload = decoded['payload'];
    final checksum = decoded['checksum']?.toString().trim() ?? '';
    if (payload is! Map<String, dynamic> || checksum.isEmpty) {
      throw const FormatException('Backup file is missing required data.');
    }
    final expected = _computeChecksum(payload);
    if (expected != checksum) {
      throw const FormatException(
        'Backup checksum mismatch — the file appears corrupted or modified.',
      );
    }

    final profileMap =
        payload['profile'] is Map<String, dynamic>
            ? payload['profile'] as Map<String, dynamic>
            : const <String, dynamic>{};
    final profile = UserProfile.fromJson(profileMap);
    final playlists = payload['playlists'] is List
        ? (payload['playlists'] as List).whereType<Map<String, dynamic>>().toList()
        : const <Map<String, dynamic>>[];
    var trackTotal = 0;
    for (final pl in playlists) {
      if (pl['tracks'] is List) {
        trackTotal += (pl['tracks'] as List).length;
      }
    }
    final liked = payload['liked'] is List ? (payload['liked'] as List).length : 0;
    final history =
        payload['play_history'] is List ? (payload['play_history'] as List).length : 0;
    final offsets = payload['lyrics_offsets'] is List
        ? (payload['lyrics_offsets'] as List).length
        : 0;
    final prefsMap = payload['preferences'] is Map<String, dynamic>
        ? payload['preferences'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final palette = SongnestPalette.fromStorage(prefsMap['palette']?.toString());
    final font = SongnestFont.fromStorage(prefsMap['font']?.toString());
    final exportedAt =
        DateTime.tryParse(payload['exported_at']?.toString() ?? '') ??
            DateTime.now();

    return ParsedSongnestBackup(
      payload: payload,
      checksum: checksum,
      summary: SongnestBackupSummary(
        displayName: profile.displayName,
        handle: profile.handle,
        playlistCount: playlists.length,
        playlistTrackCount: trackTotal,
        likedCount: liked,
        historyCount: history,
        lyricsOffsetCount: offsets,
        exportedAt: exportedAt,
        paletteLabel: palette.label,
        fontLabel: font.label,
      ),
    );
  }

  /// Seeds a validated `.songnest` backup into SQLite + PrefsStore.
  static Future<BackupRestoreReport> seedFromBackup(
    ParsedSongnestBackup parsed, {
    required LocalMusicDatabase db,
    required PrefsStore prefs,
    bool replaceExisting = false,
  }) async {
    final payload = parsed.payload;

    if (replaceExisting) {
      await db.clearUserTablesForReplace();
    }

    // 1. Seed Profile
    final profileMap = payload['profile'] is Map<String, dynamic>
        ? payload['profile'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final profile = UserProfile.fromJson(profileMap);
    await prefs.setUserProfileMap(profile.toJson());

    // 2. Seed Preferences (themes, fonts, lyrics toggle, widgets, search history)
    final prefsMap = payload['preferences'] is Map<String, dynamic>
        ? payload['preferences'] as Map<String, dynamic>
        : const <String, dynamic>{};
    if (prefsMap.isNotEmpty) {
      final tm = prefsMap['theme_mode']?.toString();
      if (tm == 'light') await prefs.setThemeMode(ThemeMode.light);
      if (tm == 'dark') await prefs.setThemeMode(ThemeMode.dark);
      if (tm == 'system') await prefs.setThemeMode(ThemeMode.system);
      if (prefsMap['amoled_mode'] is bool) {
        await prefs.setAmoledMode(prefsMap['amoled_mode'] as bool);
      }
      if (prefsMap['palette'] is String) {
        await prefs.setPalette(
          SongnestPalette.fromStorage(prefsMap['palette'] as String),
        );
      }
      if (prefsMap['font'] is String) {
        await prefs.setFont(
          SongnestFont.fromStorage(prefsMap['font'] as String),
        );
      }
      if (prefsMap['dynamic_artwork'] is bool) {
        await prefs.setDynamicArtworkAccent(prefsMap['dynamic_artwork'] as bool);
      }
      if (prefsMap['playful_motion'] is bool) {
        await prefs.setPlayfulMotion(prefsMap['playful_motion'] as bool);
      }
      if (prefsMap['autoplay_radio'] is bool) {
        await prefs.setAutoplayRadio(prefsMap['autoplay_radio'] as bool);
      }
      if (prefsMap['hide_lyrics_sync'] is bool) {
        await prefs.setHideLyricsSyncControls(
          prefsMap['hide_lyrics_sync'] as bool,
        );
      }
      if (prefsMap['search_history'] is List) {
        await prefs.clearSearchHistory();
        final list = (prefsMap['search_history'] as List)
            .map((e) => e.toString())
            .toList()
            .reversed;
        for (final q in list) {
          await prefs.addSearchHistory(q);
        }
      }
      if (prefsMap['home_widget'] is Map<String, dynamic>) {
        await prefs.setHomeWidgetConfig(
          HomeWidgetConfig.fromJson(
            prefsMap['home_widget'] as Map<String, dynamic>,
          ),
        );
      }
    }

    // 3. Seed Playlists & Tracks (merging by name+sourceUrl when not replacing)
    final existingPlaylists = await db.getPlaylists();
    final existingByKey = <String, UserPlaylist>{
      for (final p in existingPlaylists)
        '${p.name.toLowerCase()}::${p.sourceUrl.toLowerCase()}': p,
    };
    var playlistsSeeded = 0;
    var tracksSeeded = 0;
    final playlistsRaw = payload['playlists'] is List
        ? (payload['playlists'] as List).whereType<Map<String, dynamic>>()
        : const <Map<String, dynamic>>[];

    for (final pl in playlistsRaw) {
      final name = (pl['name']?.toString() ?? '').trim();
      if (name.isEmpty) continue;
      final desc = (pl['description']?.toString() ?? '').trim();
      final srcUrl = (pl['source_url']?.toString() ?? '').trim();
      final srcPlatform = (pl['source_platform']?.toString() ?? '').trim();
      final lookupKey = '${name.toLowerCase()}::${srcUrl.toLowerCase()}';
      final int plId;
      if (!replaceExisting && existingByKey.containsKey(lookupKey)) {
        plId = existingByKey[lookupKey]!.id;
      } else {
        plId = await db.createPlaylist(
          name,
          description: desc,
          sourceUrl: srcUrl,
          sourcePlatform: srcPlatform,
        );
        playlistsSeeded++;
      }

      final tracksRaw = pl['tracks'] is List
          ? (pl['tracks'] as List).whereType<Map<String, dynamic>>()
          : const <Map<String, dynamic>>[];
      for (final t in tracksRaw) {
        final id = (t['id']?.toString() ?? '').trim();
        final title = (t['title']?.toString() ?? '').trim();
        if (title.isEmpty) continue;
        final dz = (t['deezer_id'] as num?)?.toInt() ?? 0;
        final song = Song(
          id: id.isNotEmpty ? id : (dz > 0 ? 'dz-$dz' : 'seed-$title'),
          title: title,
          artist: (t['artist']?.toString() ?? '').trim(),
          album: (t['album']?.toString() ?? '').trim(),
          duration: (t['duration'] as num?)?.toInt() ?? 0,
          coverUrl: (t['cover_url']?.toString() ?? '').trim(),
          streamUrl: '',
          deezerId: dz > 0 ? dz : null,
        );
        final added = await db.addTrackToPlaylist(plId, song);
        if (added) tracksSeeded++;
      }
    }

    // 4. Seed Liked Songs
    var likedSeeded = 0;
    final likedRaw = payload['liked'] is List
        ? (payload['liked'] as List).whereType<Map<String, dynamic>>()
        : const <Map<String, dynamic>>[];
    for (final row in likedRaw) {
      final key = (row['key']?.toString() ?? '').trim();
      if (key.isEmpty) continue;
      await db.restoreLikedRow(row);
      likedSeeded++;
    }

    // 5. Seed Play History
    var historySeeded = 0;
    final historyRaw = payload['play_history'] is List
        ? (payload['play_history'] as List).whereType<Map<String, dynamic>>()
        : const <Map<String, dynamic>>[];
    for (final row in historyRaw) {
      await db.restorePlayHistoryRow(row);
      historySeeded++;
    }

    // 6. Seed Lyrics Timing Offsets
    var offsetsSeeded = 0;
    final offsetsRaw = payload['lyrics_offsets'] is List
        ? (payload['lyrics_offsets'] as List).whereType<Map<String, dynamic>>()
        : const <Map<String, dynamic>>[];
    for (final row in offsetsRaw) {
      final key = (row['key']?.toString() ?? '').trim();
      final offsetMs = (row['offset_ms'] as num?)?.toInt() ?? 0;
      if (key.isEmpty || offsetMs == 0) continue;
      await db.setLyricOffset(key, offsetMs);
      offsetsSeeded++;
    }

    // Mark onboarding completed since the user just seeded their real profile!
    await prefs.setOnboardingCompleted(true);

    return BackupRestoreReport(
      profileName: profile.displayName,
      playlistsSeeded: playlistsSeeded,
      tracksSeeded: tracksSeeded,
      likedSeeded: likedSeeded,
      historySeeded: historySeeded,
      offsetsSeeded: offsetsSeeded,
    );
  }
}
