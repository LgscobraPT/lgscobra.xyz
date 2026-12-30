import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../people/people_board.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/app_logger.dart';
import '../../utils/snackbar_helper.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/focusable_list_tile.dart';

/// Shows or hides the open profile from everyone else on the server. Draws
/// nothing where the server has no profiles.
class PublicProfileSwitch extends StatefulWidget {
  const PublicProfileSwitch({super.key, this.framed = false, this.whenPublic});

  /// With a panel of its own, for pages that have none around it.
  final bool framed;

  /// Said while it is on, in place of what others see.
  final String? whenPublic;

  @override
  State<PublicProfileSwitch> createState() => _PublicProfileSwitchState();
}

class _PublicProfileSwitchState extends State<PublicProfileSwitch> {
  /// What was asked for, while the server is being told.
  bool? _wanted;

  Future<void> _set(PeopleBoard board, bool public) async {
    if (_wanted != null) return;
    setState(() => _wanted = public);
    try {
      await board.setPublic(public);
    } catch (error, stackTrace) {
      appLogger.w('Public profile not changed', error: error, stackTrace: stackTrace);
      if (mounted) showErrorSnackBar(context, t.people.publicFailed);
    } finally {
      if (mounted) setState(() => _wanted = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final board = context.watch<PeopleBoard>();
    final me = board.me;
    if (me == null) return const SizedBox.shrink();
    final public = _wanted ?? !me.isPrivate;
    final tile = FocusableListTile(
      leading: AppIcon(public ? Symbols.visibility_rounded : Symbols.visibility_off_rounded, fill: 1),
      title: Text(t.people.publicProfile),
      subtitle: Text(public ? widget.whenPublic ?? t.people.publicOn : t.people.publicOff),
      trailing: IgnorePointer(
        child: ExcludeFocus(
          child: Switch(value: public, onChanged: _wanted == null ? (_) {} : null),
        ),
      ),
      onTap: () => _set(board, !public),
    );
    if (!widget.framed) return tile;
    final tk = tokens(context);
    return Material(
      color: tk.text.withValues(alpha: 0.045),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: tk.text.withValues(alpha: 0.06)),
      ),
      child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: tile),
    );
  }
}
