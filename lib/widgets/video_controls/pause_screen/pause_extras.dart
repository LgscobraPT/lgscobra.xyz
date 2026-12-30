import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/focusable_wrapper.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_role.dart';
import '../../../media/media_server_client.dart';
import '../../../theme/aurora.dart';
import 'pause_arriving.dart';
import 'pause_cast_panel.dart';
import 'pause_screen_controller.dart';

/// Two small buttons above the title: who is in the film, and the picture
/// without anything over it.
class PauseExtras extends StatefulWidget {
  const PauseExtras({
    super.key,
    required this.controller,
    required this.client,
    required this.arrival,
    required this.onLeave,
    this.closes = true,
    this.words = true,
  });

  final PauseScreenController controller;
  final MediaServerClient? client;
  final Animation<double> arrival;

  /// Gives a remote or keyboard back to the player's buttons.
  final VoidCallback onLeave;

  /// On a phone a tap on the picture does that already.
  final bool closes;

  /// Where there is no room for them, the faces say it all.
  final bool words;

  /// Fetches the faces on the button, a few kilobytes, before there is a pause.
  static void precache(BuildContext context, List<MediaRole> cast, {required MediaServerClient? client}) {
    for (final person in cast.take(_CastButton.most)) {
      unawaited(PauseFace.precache(context, person, client: client, size: _CastButton.face));
    }
  }

  @override
  State<PauseExtras> createState() => _PauseExtrasState();
}

class _PauseExtrasState extends State<PauseExtras> {
  final FocusNode _cast = FocusNode(debugLabel: 'PauseScreenCast');
  final FocusNode _close = FocusNode(debugLabel: 'PauseScreenClose');

  @override
  void initState() {
    super.initState();
    widget.controller.attachSpot(PauseSpot.cast, _focus);
  }

  @override
  void dispose() {
    widget.controller.detachSpot(PauseSpot.cast, _focus);
    _cast.dispose();
    _close.dispose();
    super.dispose();
  }

  bool _focus() {
    final node = widget.controller.cast.isNotEmpty ? _cast : _close;
    if (node.context == null) return false;
    node.requestFocus();
    return true;
  }

  void _up() => widget.controller.focusAbove(PauseSpot.cast);

  void _down() {
    if (!widget.controller.focusBelow(PauseSpot.cast)) widget.onLeave();
  }

  @override
  Widget build(BuildContext context) {
    final cast = widget.controller.cast;
    return PauseRising(
      arrival: widget.arrival,
      from: 0.1,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (cast.isNotEmpty)
            _CastButton(
              controller: widget.controller,
              client: widget.client,
              words: widget.words,
              focusNode: _cast,
              onRight: widget.closes ? _close.requestFocus : null,
              onUp: _up,
              onDown: _down,
            ),
          if (widget.closes) ...[
            if (cast.isNotEmpty) const SizedBox(width: 4),
            PauseRoundButton(
              icon: Symbols.crop_free_rounded,
              meaning: t.pauseScreen.close,
              focusNode: _close,
              onLeft: cast.isNotEmpty ? _cast.requestFocus : null,
              onRight: () => widget.controller.focusRightOf(PauseSpot.cast),
              onUp: _up,
              onDown: _down,
              onTap: widget.controller.dismiss,
            ),
          ],
        ],
      ),
    );
  }
}

/// Three faces of the film in one small pill.
class _CastButton extends StatefulWidget {
  const _CastButton({
    required this.controller,
    required this.client,
    required this.words,
    required this.focusNode,
    required this.onRight,
    required this.onUp,
    required this.onDown,
  });

  /// As many faces, each this large.
  static const int most = 3;
  static const double face = 26;

  final PauseScreenController controller;
  final MediaServerClient? client;
  final bool words;
  final FocusNode focusNode;
  final VoidCallback? onRight;
  final VoidCallback onUp;
  final VoidCallback onDown;

  @override
  State<_CastButton> createState() => _CastButtonState();
}

class _CastButtonState extends State<_CastButton> {
  static const double _apart = 17;

  bool _hovered = false;
  bool _focused = false;

  void _open() => widget.controller.showCast(focus: widget.focusNode.hasFocus);

  @override
  Widget build(BuildContext context) {
    final lit = _hovered || _focused;
    final faces = widget.controller.cast.take(_CastButton.most).toList();
    return FocusableWrapper(
      focusNode: widget.focusNode,
      semanticLabel: t.pauseScreen.title,
      onSelect: _open,
      onNavigateRight: widget.onRight,
      onNavigateUp: widget.onUp,
      onNavigateDown: widget.onDown,
      onFocusChange: (focused) => setState(() => _focused = focused),
      delegateFocusBorder: true,
      disableScale: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _open,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: EdgeInsets.fromLTRB(4, 4, widget.words ? 14 : 4, 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              color: lit ? const Color(0xB3101826) : const Color(0x66050A14),
              border: Border.all(color: lit ? activeBlue.withValues(alpha: 0.7) : Colors.white.withValues(alpha: 0.12)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: _CastButton.face + _apart * (faces.length - 1),
                  height: _CastButton.face,
                  child: Stack(
                    children: [
                      for (var index = faces.length - 1; index >= 0; index--)
                        AnimatedPositioned(
                          duration: const Duration(milliseconds: 160),
                          curve: Curves.easeOutCubic,
                          left: _apart * index,
                          child: PauseFace(
                            name: faces[index].tag,
                            imagePath: faces[index].thumbPath,
                            client: widget.client,
                            size: _CastButton.face,
                          ),
                        ),
                    ],
                  ),
                ),
                if (widget.words) ...[
                  const SizedBox(width: 9),
                  Text(
                    t.pauseScreen.title,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: lit ? 1 : 0.86),
                      fontSize: 13,
                      height: 1.2,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
