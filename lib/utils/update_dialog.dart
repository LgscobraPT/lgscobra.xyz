import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:url_launcher/url_launcher.dart';

import '../focus/focusable_button.dart';
import '../i18n/strings.g.dart';
import '../services/update_service.dart';
import '../theme/aurora.dart';
import '../theme/mono_tokens.dart';
import '../widgets/app_icon.dart';
import 'app_logger.dart';
import 'dialogs.dart';
import 'media_server_http_client.dart';

typedef UpdateInstaller =
    Future<void> Function(
      AppUpdate update, {
      required void Function(double progress) onProgress,
      AbortController? abort,
    });

/// Asks whether to install [update], and does it on the spot.
Future<void> showUpdateDialog(
  BuildContext context,
  AppUpdate update, {
  UpdateInstaller install = UpdateService.install,
}) => showScopedDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _UpdateDialog(update: update, install: install),
);

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({required this.update, required this.install});

  final AppUpdate update;
  final UpdateInstaller install;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  final _primaryFocus = FocusNode(debugLabel: 'Update:Primary');
  AbortController? _download;
  double _progress = 0;
  bool _failed = false;

  @override
  void dispose() {
    _download?.abort();
    _primaryFocus.dispose();
    super.dispose();
  }

  Future<void> _update() async {
    final download = AbortController();
    setState(() {
      _download = download;
      _progress = 0;
      _failed = false;
    });
    try {
      await widget.install(
        widget.update,
        abort: download,
        onProgress: (progress) {
          // Whole percents: a redraw for every packet would be hundreds.
          if (mounted && ((progress * 100).floor() != (_progress * 100).floor() || progress == 1)) {
            setState(() => _progress = progress);
          }
        },
      );
      // Windows is closing the app, and the page behind this would flash up.
      if (mounted && !Platform.isWindows) Navigator.of(context).pop();
    } catch (error, stackTrace) {
      if (download.isAborted) return;
      appLogger.w('Update not installed', error: error, stackTrace: stackTrace);
      if (!mounted) return;
      setState(() {
        _download = null;
        _failed = true;
      });
    }
  }

  void _close() => Navigator.of(context).pop();

  void _openPage() => unawaited(launchUrl(widget.update.page, mode: LaunchMode.externalApplication));

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final update = widget.update;
    final downloading = _download != null;
    return PopScope(
      canPop: !downloading,
      child: Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(28, 30, 28, 22),
            child: Column(
              mainAxisSize: .min,
              crossAxisAlignment: .stretch,
              children: [
                Center(
                  child: Container(
                    width: 64,
                    height: 64,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(shape: BoxShape.circle, gradient: tk.aurora, border: tk.auroraRim),
                    child: AppIcon(Symbols.system_update_alt_rounded, fill: 1, size: 30, color: tk.onAurora),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  t.update.askTitle(version: update.version),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 22, height: 1.25, fontWeight: .w700, letterSpacing: -0.4, color: tk.text),
                ),
                const SizedBox(height: 10),
                Text(
                  _failed
                      ? t.update.failed
                      : '${t.update.currentVersion(version: update.currentVersion)} '
                            '${Platform.isAndroid ? t.update.explainAndroid : t.update.explain}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.45,
                    color: _failed ? Theme.of(context).colorScheme.error : tk.textMuted,
                  ),
                ),
                const SizedBox(height: 24),
                AnimatedSize(
                  duration: tk.normal,
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: Column(
                    crossAxisAlignment: .stretch,
                    children: downloading ? _buildProgress(tk) : _buildActions(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildActions() => [
    FocusableButton(
      focusNode: _primaryFocus,
      autofocus: true,
      onPressed: _failed ? _openPage : _update,
      child: AuroraButton(
        onPressed: _failed ? _openPage : _update,
        expand: true,
        child: Text(_failed ? t.update.openPage : t.update.now),
      ),
    ),
    const SizedBox(height: 12),
    Row(
      children: [
        if (!_failed) ...[
          Expanded(
            child: FocusableButton(
              useBackgroundFocus: true,
              onPressed: _openPage,
              child: GlassButton(onPressed: _openPage, size: 44, child: Text(t.update.notes)),
            ),
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: FocusableButton(
            useBackgroundFocus: true,
            onPressed: _close,
            child: GlassButton(onPressed: _close, size: 44, child: Text(t.common.later)),
          ),
        ),
      ],
    ),
  ];

  List<Widget> _buildProgress(MonoTokens tk) => [
    ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(
        value: _progress > 0 && _progress < 1 ? _progress : null,
        minHeight: 8,
        color: tk.accent,
        backgroundColor: tk.text.withValues(alpha: 0.1),
      ),
    ),
    const SizedBox(height: 12),
    Text(
      _progress < 1 ? t.update.downloading(percent: (_progress * 100).floor()) : t.update.installing,
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 14, color: tk.textMuted),
    ),
    // The installer cannot be stopped halfway.
    if (_progress < 1) ...[
      const SizedBox(height: 12),
      FocusableButton(
        useBackgroundFocus: true,
        autofocus: true,
        onPressed: _close,
        child: GlassButton(onPressed: _close, size: 44, child: Text(t.common.cancel)),
      ),
    ],
  ];
}
