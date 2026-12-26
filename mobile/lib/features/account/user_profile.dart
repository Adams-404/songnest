import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';

/// Local-only Songnest user profile (zero login/auth required).
/// Persisted in `PrefsStore` and automatically included in `.songnest` backups.
@immutable
class UserProfile {
  const UserProfile({
    this.displayName = 'Music Lover',
    this.handle = '@songnest',
    this.bio = 'Listening offline & online with Songnest',
    this.avatarColorValue = 0xFF1ED760,
    this.avatarBase64 = '',
    this.joinedAt = 0,
  });

  final String displayName;
  final String handle;
  final String bio;
  final int avatarColorValue;
  final String avatarBase64;
  final int joinedAt;

  Color get avatarColor => Color(avatarColorValue);

  bool get hasCustomName =>
      displayName.trim().isNotEmpty && displayName.trim() != 'Music Lover';

  String get initials {
    final parts = displayName
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'S';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
  }

  Uint8List? get avatarBytes {
    if (avatarBase64.isEmpty) return null;
    try {
      return base64Decode(avatarBase64);
    } catch (_) {
      return null;
    }
  }

  UserProfile copyWith({
    String? displayName,
    String? handle,
    String? bio,
    int? avatarColorValue,
    String? avatarBase64,
    int? joinedAt,
  }) {
    return UserProfile(
      displayName: displayName ?? this.displayName,
      handle: handle ?? this.handle,
      bio: bio ?? this.bio,
      avatarColorValue: avatarColorValue ?? this.avatarColorValue,
      avatarBase64: avatarBase64 ?? this.avatarBase64,
      joinedAt: joinedAt ?? this.joinedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'displayName': displayName,
        'handle': handle,
        'bio': bio,
        'avatarColorValue': avatarColorValue,
        'avatarBase64': avatarBase64,
        'joinedAt': joinedAt,
      };

  factory UserProfile.fromJson(Map<String, dynamic> map) {
    if (map.isEmpty) return const UserProfile();
    final name = (map['displayName'] as String? ?? '').trim();
    final handle = (map['handle'] as String? ?? '').trim();
    final bio = (map['bio'] as String? ?? '').trim();
    return UserProfile(
      displayName: name.isEmpty ? 'Music Lover' : name,
      handle: handle.isEmpty ? '@songnest' : handle,
      bio: bio.isEmpty ? 'Listening offline & online with Songnest' : bio,
      avatarColorValue:
          (map['avatarColorValue'] as num?)?.toInt() ?? 0xFF1ED760,
      avatarBase64: map['avatarBase64'] as String? ?? '',
      joinedAt: (map['joinedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

class UserProfileController extends Notifier<UserProfile> {
  @override
  UserProfile build() {
    final map = ref.watch(prefsStoreProvider).getUserProfileMap();
    return UserProfile.fromJson(map);
  }

  Future<void> updateProfile(UserProfile next) async {
    final withJoined = next.joinedAt == 0
        ? next.copyWith(
            joinedAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
          )
        : next;
    state = withJoined;
    await ref.read(prefsStoreProvider).setUserProfileMap(withJoined.toJson());
  }

  void reloadFromPrefs() {
    state = UserProfile.fromJson(ref.read(prefsStoreProvider).getUserProfileMap());
  }
}

final userProfileProvider =
    NotifierProvider<UserProfileController, UserProfile>(
  UserProfileController.new,
);
