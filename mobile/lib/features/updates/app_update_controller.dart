import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/providers.dart';
import '../../core/native/android_installer_channel.dart';
import '../../core/theme/songnest_theme.dart';
import '../../shared/widgets/glass_container.dart';
import 'updates_service.dart';

class AppUpdateState {
  const AppUpdateState({
    this.currentVersion,
    this.latestRelease,
    this.hasUpdate = false,
    this.promptShownThisSession = false,
    this.skippedTag,
    this.checking = false,
  });

  final String? currentVersion;
  final AppRelease? latestRelease;
  final bool hasUpdate;
  final bool promptShownThisSession;
  final String? skippedTag;
  final bool checking;

  bool get shouldPrompt =>
      hasUpdate &&
      latestRelease != null &&
      !promptShownThisSession &&
      latestRelease!.tagName != skippedTag;

  AppUpdateState copyWith({
    String? currentVersion,
    AppRelease? latestRelease,
    bool? hasUpdate,
    bool? promptShownThisSession,
    String? skippedTag,
    bool? checking,
  }) {
    return AppUpdateState(
      currentVersion: currentVersion ?? this.currentVersion,
      latestRelease: latestRelease ?? this.latestRelease,
      hasUpdate: hasUpdate ?? this.hasUpdate,
      promptShownThisSession:
          promptShownThisSession ?? this.promptShownThisSession,
      skippedTag: skippedTag ?? this.skippedTag,
      checking: checking ?? this.checking,
    );
  }
}

/// Automatically checks GitHub Releases (`Icedmist/songnest`) on startup so
/// sideloaded Android installs get seamless in-app update prompts.
class AppUpdateController extends Notifier<AppUpdateState> {
  bool _disposed = false;

  @override
  AppUpdateState build() {
    ref.onDispose(() => _disposed = true);
    final skipped = ref.watch(prefsStoreProvider).getDismissedUpdateTag();
    Future.microtask(() => checkForUpdate());
    return AppUpdateState(skippedTag: skipped);
  }

  Future<void> checkForUpdate({bool clearSkipped = false}) async {
    if (state.checking) return;
    state = state.copyWith(checking: true);
    try {
      final prefs = ref.read(prefsStoreProvider);
      if (clearSkipped) {
        await prefs.setDismissedUpdateTag(null);
      }
      final svc = UpdatesService(prefs: prefs);
      final results = await Future.wait([
        svc.getCurrentVersion(),
        svc.fetchLatestRelease(),
      ]);
      if (_disposed) return;
      final version = results[0] as String;
      final release = results[1] as AppRelease?;
      final cmp =
          release != null ? compareReleaseTags(release.tagName, version) : null;
      final hasUpdate = cmp != null && cmp > 0;
      state = state.copyWith(
        currentVersion: version,
        latestRelease: release,
        hasUpdate: hasUpdate,
        skippedTag: clearSkipped ? '' : prefs.getDismissedUpdateTag(),
        checking: false,
      );
    } catch (_) {
      if (!_disposed) state = state.copyWith(checking: false);
    }
  }

  void markPromptShown() {
    if (!state.promptShownThisSession) {
      state = state.copyWith(promptShownThisSession: true);
    }
  }

  Future<void> skipVersion(String tag) async {
    await ref.read(prefsStoreProvider).setDismissedUpdateTag(tag);
    if (!_disposed) {
      state = state.copyWith(
        skippedTag: tag,
        promptShownThisSession: true,
      );
    }
  }
}

final appUpdateProvider = NotifierProvider<AppUpdateController, AppUpdateState>(
  AppUpdateController.new,
);

/// Sleek Spotify-Noir in-app update dialog with live APK download progress and
/// one-tap in-place Android `PackageInstaller.Session` installation.
Future<void> showInAppUpdateDialog(
  BuildContext context, {
  required AppRelease release,
  required String currentVersion,
  required VoidCallback onSkipVersion,
  required VoidCallback onOpenUpdatesPage,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (_) => _InAppUpdateDialog(
      release: release,
      currentVersion: currentVersion,
      onSkipVersion: onSkipVersion,
      onOpenUpdatesPage: onOpenUpdatesPage,
    ),
  );
}

class _InAppUpdateDialog extends StatefulWidget {
  const _InAppUpdateDialog({
    required this.release,
    required this.currentVersion,
    required this.onSkipVersion,
    required this.onOpenUpdatesPage,
  });

  final AppRelease release;
  final String currentVersion;
  final VoidCallback onSkipVersion;
  final VoidCallback onOpenUpdatesPage;

  @override
  State<_InAppUpdateDialog> createState() => _InAppUpdateDialogState();
}

class _InAppUpdateDialogState extends State<_InAppUpdateDialog>
    with WidgetsBindingObserver {
  final AndroidInstallerChannel _installer = AndroidInstallerChannel();
  StreamSubscription<InstallOutcome>? _sub;

  InstallCapability _capability = InstallCapability.unavailable;
  bool _working = false;
  bool _awaitingConfirm = false;
  bool _installed = false;
  double? _progress;
  int? _receivedBytes;
  int? _totalBytes;
  String? _statusText;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _probe();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _probe();
    }
  }

  Future<void> _probe() async {
    final cap = await _installer.canInstall();
    if (!mounted) return;
    setState(() => _capability = cap);
    if (cap.available && _sub == null) {
      _sub = _installer.outcomes.listen((outcome) {
        if (!mounted) return;
        setState(() {
          if (outcome.status == 'downloading') {
            _working = true;
            _progress = outcome.progress;
            _receivedBytes = outcome.receivedBytes;
            _totalBytes = outcome.totalBytes;
            _statusText = outcome.message ?? 'Downloading update…';
          } else if (outcome.status == 'staging') {
            _working = true;
            _progress = 1.0;
            _awaitingConfirm = true;
            _statusText = 'Opening Android installer…';
          } else if (outcome.status == 'installed') {
            _working = false;
            _awaitingConfirm = false;
            _installed = true;
            _statusText = 'Installed! Reopen Songnest to finish.';
          } else if (outcome.status == 'cancelled') {
            _working = false;
            _awaitingConfirm = false;
            _progress = null;
            _statusText = null;
          } else {
            _working = false;
            _awaitingConfirm = false;
            _progress = null;
            _error = outcome.message ?? 'Update failed — try again.';
          }
        });
      });
    }
  }

  Future<void> _startUpdate() async {
    final asset = pickAndroidApk(
      widget.release.assets,
      supportedAbis: _capability.abis,
    );
    if (asset == null) {
      setState(() => _error = 'No Android APK attached to this release.');
      return;
    }

    if (_capability.available) {
      if (_capability.needsPermission) {
        await _installer.openInstallSettings();
        return;
      }
      setState(() {
        _working = true;
        _error = null;
        _progress = 0.0;
        _statusText = 'Connecting…';
      });
      try {
        await _installer.install(asset.downloadUrl);
      } on PlatformException catch (e) {
        if (!mounted) return;
        setState(() {
          _working = false;
          _error = e.code == 'NEEDS_PERMISSION'
              ? 'Allow installing updates from Songnest in Settings.'
              : "Couldn't start update — try again.";
        });
      }
      return;
    }

    // Fallback: open APK in browser
    await launchUrl(
      Uri.parse(asset.downloadUrl),
      mode: LaunchMode.externalApplication,
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final apk = pickAndroidApk(
      widget.release.assets,
      supportedAbis: _capability.abis,
    );
    final pct = _progress != null ? (_progress! * 100).round() : null;
    final dlStats = (_receivedBytes != null &&
            _totalBytes != null &&
            _totalBytes! > 0)
        ? '${formatBytes(_receivedBytes!)} / ${formatBytes(_totalBytes!)} ($pct%)'
        : (_statusText ?? 'Downloading…');

    return AlertDialog(
      backgroundColor: c.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: Row(
        children: [
          const SongnestLogoMark(size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Update Available',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: c.foreground,
                  ),
                ),
                Text(
                  'v${widget.currentVersion} → ${widget.release.tagName}',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: c.primary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 280),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (apk != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: c.muted,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.android_rounded, size: 16, color: c.primary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          apk.size > 0
                              ? '${apk.name} · ${formatBytes(apk.size)}'
                              : apk.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: c.foreground,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (widget.release.body != null &&
                  widget.release.body!.trim().isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  widget.release.body!.trim(),
                  maxLines: 7,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.8,
                    height: 1.45,
                    color: c.mutedForeground,
                  ),
                ),
              ],
              if (_working || _awaitingConfirm) ...[
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: _progress != null && _progress! > 0
                        ? _progress
                        : null,
                    minHeight: 7,
                    backgroundColor: c.muted,
                    color: c.primary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _awaitingConfirm
                      ? 'Confirm install in the Android prompt…'
                      : dlStats,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: c.primary,
                  ),
                ),
              ],
              if (_installed) ...[
                const SizedBox(height: 12),
                Text(
                  'Update installed! Reopen Songnest to enjoy ${widget.release.tagName}.',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: c.primary,
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: c.destructive,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (!_working)
          TextButton(
            onPressed: () {
              widget.onSkipVersion();
              Navigator.pop(context);
            },
            child: Text(
              'Skip',
              style: TextStyle(color: c.mutedForeground),
            ),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(_working ? 'Hide' : 'Later'),
        ),
        FilledButton.icon(
          onPressed: _working || _installed ? null : _startUpdate,
          style: FilledButton.styleFrom(
            backgroundColor: c.primary,
            foregroundColor: c.primaryForeground,
            shape: const StadiumBorder(),
          ),
          icon: Icon(
            _capability.available && _capability.needsPermission
                ? Icons.security_rounded
                : Icons.system_update_rounded,
            size: 17,
          ),
          label: Text(
            _capability.available && _capability.needsPermission
                ? 'Allow Installs'
                : 'Update Now',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }
}
