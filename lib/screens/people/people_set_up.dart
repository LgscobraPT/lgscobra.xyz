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

/// Where putting the add-on on the server stands.
enum PeopleInstallStep { waiting, installing, restarting }

/// Asks, installs the add-on and waits for the server to come back.
mixin PeopleInstall<T extends StatefulWidget> on State<T> {
  static const _askEvery = Duration(seconds: 3);

  PeopleInstallStep step = PeopleInstallStep.waiting;

  Future<void> putOnServer({
    required Future<void> Function()? install,
    required String question,
    required String action,
    required String done,
    required bool Function(PeopleBoard board) isDone,
    required Duration patience,
  }) async {
    if (step != PeopleInstallStep.waiting || install == null) return;
    final board = context.read<PeopleBoard>();
    final agreed = await showConfirmDialog(
      context,
      title: question,
      message: t.people.setUpWarning,
      confirmText: action,
      cancelText: t.common.cancel,
    );
    if (!agreed || !mounted) return;
    setState(() => step = PeopleInstallStep.installing);
    try {
      await install();
    } catch (error, stackTrace) {
      appLogger.w('People add-on not installed', error: error, stackTrace: stackTrace);
      _end(t.people.setUpFailed);
      return;
    }
    if (!mounted) return;
    setState(() => step = PeopleInstallStep.restarting);
    final until = DateTime.now().add(patience);
    while (mounted && DateTime.now().isBefore(until)) {
      await Future<void>.delayed(_askEvery);
      await board.refresh();
      if (isDone(board)) {
        showMainSnackBar(done);
        if (mounted) setState(() => step = PeopleInstallStep.waiting);
        return;
      }
    }
    _end(t.people.setUpLate);
  }

  void _end(String message) {
    if (!mounted) return;
    setState(() => step = PeopleInstallStep.waiting);
    showErrorSnackBar(context, message);
  }

  /// What is happening, in place of the button that began it.
  Widget buildProgress(BuildContext context) {
    final tk = tokens(context);
    return Row(
      key: const ValueKey('busy'),
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: tk.text)),
        const SizedBox(width: 14),
        Flexible(
          child: Text(
            step == PeopleInstallStep.installing ? t.people.installing : t.people.restarting,
            style: TextStyle(color: tk.text, fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}

class _PeopleSetUpState extends State<PeopleSetUp> with PeopleInstall {
  Future<void> _start() => putOnServer(
    install: widget.install ?? administratorClient(context)?.installPeopleAddOn,
    question: t.people.setUpQuestion,
    action: t.people.setUp,
    done: t.people.setUpDone,
    // This page makes way for the people as soon as there are any.
    isDone: (board) => board.isAvailable ?? false,
    patience: widget.patience,
  );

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
                  child: step == PeopleInstallStep.waiting
                      ? FocusableButton(
                          key: const ValueKey('start'),
                          autofocus: true,
                          onPressed: () => unawaited(_start()),
                          child: AuroraButton(onPressed: () => unawaited(_start()), child: Text(t.people.setUp)),
                        )
                      : buildProgress(context),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Offers whoever runs the server the add-on this app was made with, while the
/// server has an older one. Draws nothing for everyone else.
class PeopleUpdate extends StatefulWidget {
  const PeopleUpdate({super.key, this.install, this.isAdministrator, this.patience = const Duration(minutes: 3)});

  /// Replace the server in tests.
  final Future<void> Function()? install;
  final bool? isAdministrator;
  final Duration patience;

  @override
  State<PeopleUpdate> createState() => _PeopleUpdateState();
}

class _PeopleUpdateState extends State<PeopleUpdate> with PeopleInstall {
  Future<void> _start() => putOnServer(
    install: widget.install ?? administratorClient(context)?.installPeopleAddOn,
    question: t.people.updateQuestion,
    action: t.people.update,
    done: t.people.updateDone,
    isDone: (board) => (board.isAvailable ?? false) && !board.isOutdated,
    patience: widget.patience,
  );

  @override
  Widget build(BuildContext context) {
    final outdated = context.select<PeopleBoard, bool>((board) => board.isOutdated);
    if (!outdated && step == PeopleInstallStep.waiting) return const SizedBox.shrink();
    final runsServer = widget.isAdministrator ?? administratorClient(context) != null;
    if (!runsServer) return const SizedBox.shrink();
    final tk = tokens(context);
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          t.people.updateReady,
          style: TextStyle(color: tk.text, fontSize: 16.5, height: 1.3, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 3),
        Text(t.people.updateHint, style: TextStyle(color: tk.text.withValues(alpha: 0.7), fontSize: 14, height: 1.4)),
      ],
    );
    final action = step == PeopleInstallStep.waiting
        ? FocusableButton(
            onPressed: () => unawaited(_start()),
            child: AuroraButton(height: 42, onPressed: () => unawaited(_start()), child: Text(t.people.update)),
          )
        : buildProgress(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
      decoration: BoxDecoration(
        color: tk.text.withValues(alpha: 0.055),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tk.text.withValues(alpha: 0.10)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) => constraints.maxWidth < 560
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [words, const SizedBox(height: 14), action],
              )
            : Row(
                children: [
                  Expanded(child: words),
                  const SizedBox(width: 24),
                  action,
                ],
              ),
      ),
    );
  }
}
