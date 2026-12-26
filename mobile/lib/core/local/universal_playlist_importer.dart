import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../models/music_models.dart';
import 'deezer_client.dart';
import 'spotify_importer.dart';

const _browserUa =
    'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

/// Supported external music platforms for zero-login playlist auto-pull.
enum PlaylistPlatform {
  youtubeMusic(
    key: 'youtube_music',
    label: 'YouTube Music',
    badgeColor: Color(0xFFFF0033),
  ),
  youtube(
    key: 'youtube',
    label: 'YouTube',
    badgeColor: Color(0xFFFF0000),
  ),
  spotify(
    key: 'spotify',
    label: 'Spotify',
    badgeColor: Color(0xFF1ED760),
  ),
  deezer(
    key: 'deezer',
    label: 'Deezer',
    badgeColor: Color(0xFFA238FF),
  ),
  appleMusic(
    key: 'apple_music',
    label: 'Apple Music',
    badgeColor: Color(0xFFFA243C),
  ),
  soundcloud(
    key: 'soundcloud',
    label: 'SoundCloud',
    badgeColor: Color(0xFFFF5500),
  ),
  unknown(
    key: 'custom',
    label: 'Playlist',
    badgeColor: Color(0xFF6B7280),
  );

  const PlaylistPlatform({
    required this.key,
    required this.label,
    required this.badgeColor,
  });

  final String key;
  final String label;
  final Color badgeColor;

  static PlaylistPlatform fromKey(String raw) {
    for (final p in values) {
      if (p.key == raw) return p;
    }
    return PlaylistPlatform.unknown;
  }
}

/// Detects the source streaming platform from a pasted playlist URL.
PlaylistPlatform detectPlaylistPlatform(String input) {
  final raw = input.trim().toLowerCase();
  if (raw.isEmpty) return PlaylistPlatform.unknown;
  if (raw.contains('music.youtube.com')) return PlaylistPlatform.youtubeMusic;
  if (raw.contains('youtube.com') || raw.contains('youtu.be')) {
    return extractYoutubePlaylistId(input) != null
        ? PlaylistPlatform.youtube
        : PlaylistPlatform.unknown;
  }
  if (raw.contains('spotify.com/playlist/') ||
      raw.startsWith('spotify:playlist:')) {
    return PlaylistPlatform.spotify;
  }
  if (raw.contains('deezer.com') && extractDeezerPlaylistId(input) != null) {
    return PlaylistPlatform.deezer;
  }
  if (raw.contains('music.apple.com') && raw.contains('/playlist/')) {
    return PlaylistPlatform.appleMusic;
  }
  if (raw.contains('soundcloud.com/') && raw.contains('/sets/')) {
    return PlaylistPlatform.soundcloud;
  }
  return PlaylistPlatform.unknown;
}

/// Extracts a YouTube / YouTube Music playlist ID (`PL...`, `OLAK5uy_...`,
/// `RDCLAK5uy_...`, `VL...`) from URLs or raw `list=` query params.
String? extractYoutubePlaylistId(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri != null) {
    final listParam = uri.queryParameters['list']?.trim();
    if (listParam != null && listParam.length >= 8) {
      return listParam;
    }
  }
  final m = RegExp(r'[?&]list=([A-Za-z0-9_-]{8,})').firstMatch(trimmed);
  return m?.group(1);
}

/// Extracts a numeric Deezer playlist ID from `https://www.deezer.com/playlist/12345`
/// or `https://www.deezer.com/en/playlist/12345`.
int? extractDeezerPlaylistId(String input) {
  final m = RegExp(r'deezer\.com/(?:[a-z]{2}/)?playlist/(\d+)', caseSensitive: false)
      .firstMatch(input.trim());
  if (m == null) return null;
  return int.tryParse(m.group(1)!);
}

/// Cleans common YouTube / YouTube Music title & channel noise for better matching.
SpotifyTrackInfo cleanYoutubeTrackMetadata({
  required String rawTitle,
  required String rawAuthor,
  int durationSeconds = 0,
  String uri = '',
}) {
  var artist = rawAuthor
      .replaceAll(RegExp(r'\s*-\s*Topic$', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*VEVO$', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*Official$', caseSensitive: false), '')
      .trim();
  var title = rawTitle
      .replaceAll(
        RegExp(
          r'\s*[\(\[]\s*(official\s*(music\s*)?(video|audio|lyric\s*video|visualizer)|lyrics?|hd|4k|hq|audio|mv|prod\.?[^\)\]]*)\s*[\)\]]',
          caseSensitive: false,
        ),
        '',
      )
      .trim();

  // Split "Artist - Title" if present on standard YouTube uploads.
  final dashMatch = RegExp(r'^(.+?)\s+[-–—]\s+(.+)$').firstMatch(title);
  if (dashMatch != null) {
    final left = dashMatch.group(1)!.trim();
    final right = dashMatch.group(2)!.trim();
    if (left.isNotEmpty && right.isNotEmpty) {
      artist = left;
      title = right;
    }
  }
  return SpotifyTrackInfo(
    title: title.isEmpty ? rawTitle.trim() : title,
    artist: artist,
    duration: durationSeconds,
    uri: uri,
  );
}

/// Parses Apple Music public playlist HTML (JSON-LD `MusicPlaylist` or embedded track items).
({String name, String coverUrl, List<SpotifyTrackInfo> tracks})
    parseAppleMusicPlaylistHtml(String html) {
  var name = 'Apple Music Playlist';
  var coverUrl = '';
  final tracks = <SpotifyTrackInfo>[];

  // Try JSON-LD first (`<script type="application/ld+json">`)
  final ldMatches = RegExp(
    r'<script[^>]*type="application/ld\+json"[^>]*>(.*?)</script>',
    dotAll: true,
    caseSensitive: false,
  ).allMatches(html);

  for (final m in ldMatches) {
    final raw = m.group(1)?.trim() ?? '';
    if (raw.isEmpty) continue;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> &&
          (decoded['@type'] == 'MusicPlaylist' || decoded['track'] is List)) {
        final rawName = decoded['name']?.toString().trim() ?? '';
        if (rawName.isNotEmpty) name = rawName;
        final img = decoded['image'];
        if (img is String && img.isNotEmpty) {
          coverUrl = img;
        } else if (img is List && img.isNotEmpty) {
          coverUrl = img.first.toString();
        }
        final trackList = decoded['track'];
        if (trackList is List) {
          for (final item in trackList.whereType<Map<String, dynamic>>()) {
            final t = item['name']?.toString().trim() ?? '';
            if (t.isEmpty) continue;
            var artist = '';
            final by = item['byArtist'];
            if (by is Map<String, dynamic>) {
              artist = by['name']?.toString().trim() ?? '';
            } else if (by is List && by.isNotEmpty && by.first is Map) {
              artist = (by.first as Map)['name']?.toString().trim() ?? '';
            }
            tracks.add(SpotifyTrackInfo(title: t, artist: artist));
          }
        }
      }
    } catch (_) {
      // Ignore malformed script tags.
    }
  }

  // Fallback: meta og:title + embedded Apple serialized song attributes
  if (tracks.isEmpty) {
    final ogTitle = RegExp(r'<meta[^>]+property="og:title"[^>]+content="([^"]+)"')
        .firstMatch(html);
    if (ogTitle != null) {
      name = ogTitle.group(1)!.replaceAll(RegExp(r'\s+on Apple Music$'), '').trim();
    }
    final songMatches = RegExp(
      r'"artistName"\s*:\s*"([^"]+)"[^\}]{0,400}"name"\s*:\s*"([^"]+)"',
    ).allMatches(html);
    final seen = <String>{};
    for (final sm in songMatches) {
      final artist = _unescapeJsonString(sm.group(1) ?? '');
      final title = _unescapeJsonString(sm.group(2) ?? '');
      final key = '${artist.toLowerCase()}::${title.toLowerCase()}';
      if (title.isNotEmpty && seen.add(key)) {
        tracks.add(SpotifyTrackInfo(title: title, artist: artist));
      }
      if (tracks.length >= kMaxSpotifyImportTracks) break;
    }
  }

  return (name: name, coverUrl: coverUrl, tracks: tracks);
}

/// Parses SoundCloud public playlist HTML (`window.__sc_hydration`).
({String name, String coverUrl, List<SpotifyTrackInfo> tracks})
    parseSoundCloudPlaylistHtml(String html) {
  var name = 'SoundCloud Playlist';
  var coverUrl = '';
  final tracks = <SpotifyTrackInfo>[];

  final match = RegExp(
    r'window\.__sc_hydration\s*=\s*(\[.*?\]);',
    dotAll: true,
  ).firstMatch(html);
  if (match == null) {
    return (name: name, coverUrl: coverUrl, tracks: tracks);
  }
  try {
    final list = jsonDecode(match.group(1)!);
    if (list is! List) return (name: name, coverUrl: coverUrl, tracks: tracks);
    for (final entry in list.whereType<Map<String, dynamic>>()) {
      if (entry['hydratable'] == 'playlist') {
        final data = entry['data'];
        if (data is! Map<String, dynamic>) continue;
        final rawTitle = data['title']?.toString().trim() ?? '';
        if (rawTitle.isNotEmpty) name = rawTitle;
        coverUrl = data['artwork_url']?.toString().trim() ?? '';
        final items = data['tracks'];
        if (items is List) {
          for (final item in items.whereType<Map<String, dynamic>>()) {
            final t = item['title']?.toString().trim() ?? '';
            if (t.isEmpty) continue;
            final user = item['user'] as Map<String, dynamic>?;
            final artist = user?['username']?.toString().trim() ?? '';
            final durMs = (item['duration'] as num?)?.toInt() ?? 0;
            tracks.add(
              cleanYoutubeTrackMetadata(
                rawTitle: t,
                rawAuthor: artist,
                durationSeconds: durMs > 0 ? (durMs ~/ 1000) : 0,
              ),
            );
          }
        }
      }
    }
  } catch (_) {}
  return (name: name, coverUrl: coverUrl, tracks: tracks);
}

String _unescapeJsonString(String raw) {
  try {
    return jsonDecode('"$raw"').toString();
  } catch (_) {
    return raw;
  }
}

/// Unified multi-platform playlist importer supporting YouTube Music, YouTube,
/// Spotify, Deezer, Apple Music, SoundCloud, and CSV/plain-text lists.
class UniversalPlaylistImporter {
  UniversalPlaylistImporter({
    required this.deezer,
    http.Client Function()? clientFactory,
    YoutubeExplode Function()? youtubeFactory,
  })  : _clientFactory = clientFactory ?? http.Client.new,
        _youtubeFactory = youtubeFactory ?? YoutubeExplode.new,
        _spotify = SpotifyImporter(
          deezer: deezer,
          clientFactory: clientFactory,
        );

  final DeezerClient deezer;
  final http.Client Function() _clientFactory;
  final YoutubeExplode Function() _youtubeFactory;
  final SpotifyImporter _spotify;

  Future<({SpotifyPreviewResult result, PlaylistPlatform platform})>
      previewFromUrl(
    String url, {
    String? customName,
    void Function(String status)? onStatus,
    SpotifyProgressCallback? onProgress,
  }) async {
    final trimmed = url.trim();
    final platform = detectPlaylistPlatform(trimmed);
    switch (platform) {
      case PlaylistPlatform.spotify:
        final res = await _spotify.previewFromUrl(
          trimmed,
          customName: customName,
          onStatus: onStatus,
          onProgress: onProgress,
        );
        return (result: res, platform: PlaylistPlatform.spotify);

      case PlaylistPlatform.youtubeMusic:
      case PlaylistPlatform.youtube:
        final res = await _previewFromYoutube(
          trimmed,
          platform: platform,
          customName: customName,
          onStatus: onStatus,
          onProgress: onProgress,
        );
        return (result: res, platform: platform);

      case PlaylistPlatform.deezer:
        final res = await _previewFromDeezer(
          trimmed,
          customName: customName,
          onStatus: onStatus,
          onProgress: onProgress,
        );
        return (result: res, platform: PlaylistPlatform.deezer);

      case PlaylistPlatform.appleMusic:
        final res = await _previewFromAppleMusic(
          trimmed,
          customName: customName,
          onStatus: onStatus,
          onProgress: onProgress,
        );
        return (result: res, platform: PlaylistPlatform.appleMusic);

      case PlaylistPlatform.soundcloud:
        final res = await _previewFromSoundCloud(
          trimmed,
          customName: customName,
          onStatus: onStatus,
          onProgress: onProgress,
        );
        return (result: res, platform: PlaylistPlatform.soundcloud);

      case PlaylistPlatform.unknown:
        throw Exception(
          'Unsupported playlist link. Paste a public YouTube Music, YouTube, '
          'Spotify, Deezer, Apple Music, or SoundCloud playlist URL.',
        );
    }
  }

  Future<SpotifyPreviewResult> previewFromCsv(
    String csvOrText, {
    String? customName,
    void Function(String status)? onStatus,
    SpotifyProgressCallback? onProgress,
  }) =>
      _spotify.previewFromCsv(
        csvOrText,
        customName: customName,
        onStatus: onStatus,
        onProgress: onProgress,
      );

  Future<SpotifyPreviewResult> _previewFromYoutube(
    String url, {
    required PlaylistPlatform platform,
    String? customName,
    void Function(String status)? onStatus,
    SpotifyProgressCallback? onProgress,
  }) async {
    final playlistId = extractYoutubePlaylistId(url);
    if (playlistId == null) {
      throw Exception('Could not read a YouTube playlist ID from that URL.');
    }
    onStatus?.call('Pulling ${platform.label} playlist...');
    final yt = _youtubeFactory();
    try {
      final pl = await yt.playlists.get(playlistId);
      final rawTracks = <SpotifyTrackInfo>[];
      await for (final video in yt.playlists.getVideos(playlistId)) {
        rawTracks.add(
          cleanYoutubeTrackMetadata(
            rawTitle: video.title,
            rawAuthor: video.author,
            durationSeconds: video.duration?.inSeconds ?? 0,
            uri: video.url,
          ),
        );
        if (rawTracks.length % 25 == 0) {
          onStatus?.call('Pulled ${rawTracks.length} tracks from ${platform.label}...');
        }
        if (rawTracks.length >= kMaxSpotifyImportTracks) break;
      }
      if (rawTracks.isEmpty) {
        throw Exception(
          'No tracks found. Make sure the ${platform.label} playlist is Public or Unlisted.',
        );
      }
      final name = (customName != null && customName.trim().isNotEmpty)
          ? customName.trim()
          : (pl.title.trim().isNotEmpty ? pl.title.trim() : '${platform.label} Playlist');
      onStatus?.call('Matching ${rawTracks.length} tracks in Songnest...');
      final matched = await _spotify.matchTracks(
        rawTracks,
        onProgress: onProgress,
      );
      return SpotifyPreviewResult(
        playlistName: name,
        coverUrl: pl.thumbnails.highResUrl,
        sourceUrl: url,
        tracks: matched,
        truncated: rawTracks.length >= kMaxSpotifyImportTracks,
        totalInPlaylist: pl.videoCount ?? rawTracks.length,
      );
    } finally {
      yt.close();
    }
  }

  Future<SpotifyPreviewResult> _previewFromDeezer(
    String url, {
    String? customName,
    void Function(String status)? onStatus,
    SpotifyProgressCallback? onProgress,
  }) async {
    final playlistId = extractDeezerPlaylistId(url);
    if (playlistId == null) {
      throw Exception('Could not read a Deezer playlist ID from that link.');
    }
    onStatus?.call('Pulling Deezer playlist...');
    final client = _clientFactory();
    try {
      final metaRes = await client
          .get(
            Uri.parse('https://api.deezer.com/playlist/$playlistId'),
            headers: {'User-Agent': _browserUa},
          )
          .timeout(const Duration(seconds: 15));
      if (metaRes.statusCode < 200 || metaRes.statusCode >= 300) {
        throw Exception('Deezer playlist is unavailable (HTTP ${metaRes.statusCode}).');
      }
      final meta = jsonDecode(metaRes.body);
      if (meta is! Map<String, dynamic> || meta['error'] != null) {
        throw Exception('Deezer playlist could not be read. Make sure it is public.');
      }
      final rawTitle = meta['title']?.toString().trim() ?? 'Deezer Playlist';
      final name = (customName != null && customName.trim().isNotEmpty)
          ? customName.trim()
          : rawTitle;
      final coverUrl = (meta['picture_xl'] ?? meta['picture_big'] ?? '').toString();
      final totalInPlaylist = (meta['nb_tracks'] as num?)?.toInt();

      final items = <SpotifyPreviewItem>[];
      var index = 0;
      const pageSize = 100;
      while (items.length < kMaxSpotifyImportTracks) {
        final trRes = await client
            .get(
              Uri.parse(
                'https://api.deezer.com/playlist/$playlistId/tracks?index=$index&limit=$pageSize',
              ),
              headers: {'User-Agent': _browserUa},
            )
            .timeout(const Duration(seconds: 15));
        if (trRes.statusCode < 200 || trRes.statusCode >= 300) break;
        final body = jsonDecode(trRes.body);
        final data = body is Map<String, dynamic> ? body['data'] : null;
        if (data is! List || data.isEmpty) break;
        for (final raw in data.whereType<Map<String, dynamic>>()) {
          final dz = (raw['id'] as num?)?.toInt() ?? 0;
          final title = raw['title']?.toString().trim() ?? '';
          final artistMap = raw['artist'] as Map<String, dynamic>?;
          final artist = artistMap?['name']?.toString().trim() ?? '';
          final albumMap = raw['album'] as Map<String, dynamic>?;
          final album = albumMap?['title']?.toString().trim() ?? '';
          final cover = (albumMap?['cover_xl'] ??
                  albumMap?['cover_big'] ??
                  albumMap?['cover_medium'] ??
                  '')
              .toString();
          final dur = (raw['duration'] as num?)?.toInt() ?? 0;
          if (title.isEmpty || dz <= 0) continue;
          final hit = SearchHit(
            dz: dz,
            title: title,
            artist: artist,
            album: album,
            duration: dur,
            cover: cover,
          );
          items.add(
            SpotifyPreviewItem(
              spotify: SpotifyTrackInfo(
                title: title,
                artist: artist,
                duration: dur,
              ),
              match: SpotifyMatchedTrack(hit: hit, confidence: 100),
            ),
          );
          onProgress?.call(
            items.length,
            totalInPlaylist ?? items.length,
            title,
          );
        }
        if (data.length < pageSize) break;
        index += pageSize;
      }

      if (items.isEmpty) {
        throw Exception('No tracks found in this Deezer playlist.');
      }
      return SpotifyPreviewResult(
        playlistName: name,
        coverUrl: coverUrl,
        sourceUrl: url,
        tracks: items,
        truncated: items.length >= kMaxSpotifyImportTracks,
        totalInPlaylist: totalInPlaylist ?? items.length,
      );
    } finally {
      client.close();
    }
  }

  Future<SpotifyPreviewResult> _previewFromAppleMusic(
    String url, {
    String? customName,
    void Function(String status)? onStatus,
    SpotifyProgressCallback? onProgress,
  }) async {
    onStatus?.call('Pulling Apple Music playlist...');
    final client = _clientFactory();
    try {
      final res = await client
          .get(Uri.parse(url), headers: {'User-Agent': _browserUa})
          .timeout(const Duration(seconds: 15));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('Apple Music playlist could not be opened (HTTP ${res.statusCode}).');
      }
      final parsed = parseAppleMusicPlaylistHtml(res.body);
      if (parsed.tracks.isEmpty) {
        throw Exception(
          'No tracks found in that Apple Music link. Make sure the playlist is public.',
        );
      }
      final name = (customName != null && customName.trim().isNotEmpty)
          ? customName.trim()
          : parsed.name;
      onStatus?.call('Matching ${parsed.tracks.length} tracks in Songnest...');
      final matched = await _spotify.matchTracks(
        parsed.tracks,
        onProgress: onProgress,
      );
      return SpotifyPreviewResult(
        playlistName: name,
        coverUrl: parsed.coverUrl,
        sourceUrl: url,
        tracks: matched,
        truncated: false,
        totalInPlaylist: parsed.tracks.length,
      );
    } finally {
      client.close();
    }
  }

  Future<SpotifyPreviewResult> _previewFromSoundCloud(
    String url, {
    String? customName,
    void Function(String status)? onStatus,
    SpotifyProgressCallback? onProgress,
  }) async {
    onStatus?.call('Pulling SoundCloud playlist...');
    final client = _clientFactory();
    try {
      final res = await client
          .get(Uri.parse(url), headers: {'User-Agent': _browserUa})
          .timeout(const Duration(seconds: 15));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('SoundCloud playlist could not be opened (HTTP ${res.statusCode}).');
      }
      final parsed = parseSoundCloudPlaylistHtml(res.body);
      if (parsed.tracks.isEmpty) {
        throw Exception(
          'No tracks found in that SoundCloud set. Make sure the playlist is public.',
        );
      }
      final name = (customName != null && customName.trim().isNotEmpty)
          ? customName.trim()
          : parsed.name;
      onStatus?.call('Matching ${parsed.tracks.length} tracks in Songnest...');
      final matched = await _spotify.matchTracks(
        parsed.tracks,
        onProgress: onProgress,
      );
      return SpotifyPreviewResult(
        playlistName: name,
        coverUrl: parsed.coverUrl,
        sourceUrl: url,
        tracks: matched,
        truncated: false,
        totalInPlaylist: parsed.tracks.length,
      );
    } finally {
      client.close();
    }
  }
}
