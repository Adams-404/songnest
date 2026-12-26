import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// Displays track cover artwork from either a local `file://` path (offline
/// downloads) or a remote `http(s)://` URL with graceful fallback.
class SongArtwork extends StatelessWidget {
  const SongArtwork({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.borderRadius = 12,
    this.fit = BoxFit.cover,
    this.iconSize,
  });

  final String url;
  final double? width;
  final double? height;
  final double borderRadius;
  final BoxFit fit;
  final double? iconSize;

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        color: const Color(0xFF282828),
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.music_note_rounded,
        size: iconSize ?? ((width ?? 48) * 0.44),
        color: const Color(0xFF8C8C8C),
      ),
    );

    final trimmed = url.trim();
    if (trimmed.isEmpty) return placeholder;

    if (trimmed.startsWith('file://')) {
      final file = File(trimmed.substring(7));
      return ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: Image.file(
          file,
          width: width,
          height: height,
          fit: fit,
          errorBuilder: (_, _, _) => placeholder,
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: CachedNetworkImage(
        imageUrl: trimmed,
        width: width,
        height: height,
        fit: fit,
        placeholder: (_, _) => placeholder,
        errorWidget: (_, _, _) => placeholder,
      ),
    );
  }
}

/// Raw image widget supporting both `file://` local cover files and remote
/// `http(s)://` URLs — suitable for blurred ambient backdrops.
class SongArtworkImage extends StatelessWidget {
  const SongArtworkImage({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.color,
    this.colorBlendMode,
  });

  final String url;
  final BoxFit fit;
  final Color? color;
  final BlendMode? colorBlendMode;

  @override
  Widget build(BuildContext context) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return const SizedBox.shrink();
    if (trimmed.startsWith('file://')) {
      return Image.file(
        File(trimmed.substring(7)),
        fit: fit,
        color: color,
        colorBlendMode: colorBlendMode,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
    }
    return CachedNetworkImage(
      imageUrl: trimmed,
      fit: fit,
      color: color,
      colorBlendMode: colorBlendMode,
      errorWidget: (_, _, _) => const SizedBox.shrink(),
    );
  }
}
