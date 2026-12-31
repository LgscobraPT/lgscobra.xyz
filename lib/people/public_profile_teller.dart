import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../handoff/handoff_desk.dart';
import '../i18n/strings.g.dart';
import '../services/settings_service.dart';
import '../utils/snackbar_helper.dart';
import 'people_board.dart';

/// Tells each profile, the first time there are public profiles, that others
/// can see it: they are on without anyone having asked for them.
class PublicProfileTeller extends StatefulWidget {
  const PublicProfileTeller({super.key, required this.child});

  final Widget child;

  @override
  State<PublicProfileTeller> createState() => _PublicProfileTellerState();
}

class _PublicProfileTellerState extends State<PublicProfileTeller> {
  static const _pref = SettingsService.publicProfileTold;

  late final PeopleBoard _board = context.read<PeopleBoard>();

  @override
  void initState() {
    super.initState();
    _board.addListener(_look);
  }

  @override
  void dispose() {
    _board.removeListener(_look);
    super.dispose();
  }

  void _look() {
    final me = _board.me;
    final settings = SettingsService.instanceOrNull;
    if (me == null || settings == null) return;
    // It would lie over the buttons of the film to go on with, which is there
    // for a moment only. This can wait for the next time people are asked for.
    if (Provider.of<HandoffDesk?>(context, listen: false)?.offer != null) return;
    _board.removeListener(_look);
    final told = settings.read(_pref);
    if (told.contains(_board.profileId)) return;
    unawaited(settings.write(_pref, {...told, _board.profileId}.toList()));
    if (!me.isPrivate) showMainSnackBar(t.people.noticeShort, duration: const Duration(seconds: 8));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
