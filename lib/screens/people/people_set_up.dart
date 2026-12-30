import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_button.dart';
import '../../i18n/strings.g.dart';
import '../../people/people_board.dart';
import '../../services/jellyfin_client.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/app_logger.dart';
import '../../utils/dialogs.dart';
import '../../utils/snackbar_helper.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/sign_in_posters_tile.dart' show administratorClient;

/// Stands in for the people while the server has no profiles: whoever runs it
/// can turn them on from here, everyone else learns why the page is empty.
class PeopleSetUp extends StatefulWidget {
  const PeopleSetUp({super.key, this.install, this.isAdministrator, this.patience = const Duration(minutes: 3)});

  /// Replace the server in tests.
  final Future<void> Function()? install;
  final bool? isAdministrator;

  /// How long the server may take to come back.
  final Duration patience;

  @override
  State<PeopleSetUp> createState() => _PeopleSetUpState();
}

enum _Step { waiting, installing, restarting }

class _PeopleSetUpState extends State<PeopleSetUp> {
  static const _askEvery = Duration(seconds: 3);

  _Step _step = _Step.waiting;

  Future<void> _start() async {
    if (_step != _Step.waiting) return;
    final board = context.read<PeopleBoard>();
    final JellyfinClient? client = widget.install == null ? administratorClient(context) : null;
    final install = widget.install ?? client?.installPeopleAddOn;
    if (install == null) return;
    final agreed = await showConfirmDialog(
      context,
      title: t.people.setUpQuestion,
      message: t.people.setUpWarning,
      confirmText: t.people.setUp,
      cancelText: t.common.cancel,
    );
    if (!agreed || !mounted) return;
    setState(() => _step = _Step.installing);
    try {
      await install();
    } catch (error, stackTrace) {
      appLogger.w('People add-on not installed', error: error, stackTrace: stackTrace);
      _end(t.people.setUpFailed);
      return;
    }
    if (!mounted) return;
    setState(() => _step = _Step.restarting);
    final until = DateTime.now().add(widget.patience);
    while (mounted && DateTime.now().isBefore(until)) {
      await Future<void>.delayed(_askEvery);
      await board.refresh();
      // This page makes way for the people as soon as there are any.
      if (board.isAvailable ?? false) {
        showMainSnackBar(t.people.setUpDone);
        return;
      }
    }
    _end(t.people.setUpLate);
  }

  void _end(String message) {
    if (!mounted) return;
    setState(() => _step = _Step.waiting);
    showErrorSnackBar(context, message);
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final runsServer = widget.isAdministrator ?? administratorClient(context) != null;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(Symbols.group_rounded, fill: 1, size: 56, color: tk.text.withValues(alpha: 0.8)),
              const SizedBox(height: 20),
              Text(
                t.people.notReady,
                textAlign: TextAlign.center,
                style: TextStyle(color: tk.text, fontSize: 24, height: 1.25, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              Text(
                runsServer ? t.people.setUpHint : t.people.notReadyHint,
                textAlign: TextAlign.center,
                style: TextStyle(color: tk.textMuted, fontSize: 15, height: 1.5),
              ),
              if (runsServer) ...[
                const SizedBox(height: 26),
                AnimatedSwitcher(
                  duration: tk.normal,
                  child: _step == _Step.waiting
                      ? FocusableButton(
                          key: const ValueKey('start'),
                          autofocus: true,
                          onPressed: () => unawaited(_start()),
                          child: AuroraButton(onPressed: () => unawaited(_start()), child: Text(t.people.setUp)),
                        )
                      : Row(
                          key: const ValueKey('busy'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox.square(
                              dimension: 22,
                              child: CircularProgressIndicator(strokeWidth: 2.5, color: tk.text),
                            ),
                            const SizedBox(width: 14),
                            Flexible(
                              child: Text(
                                _step == _Step.installing ? t.people.installing : t.people.restarting,
                                style: TextStyle(color: tk.text, fontSize: 15, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
