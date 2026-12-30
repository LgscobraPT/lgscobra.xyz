import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/card_focus_scope.dart';
import '../../../focus/focus_theme.dart';
import '../../../focus/focusable_wrapper.dart';
import '../../../i18n/strings.g.dart';
import '../../../theme/aurora.dart';
import '../../../theme/mono_tokens.dart';
import '../../app_icon.dart';
import 'mouse_press_action.dart';
import 'player_focus_disc.dart';

/// The one large control of the player: a disc in the theme's gradient.
///
/// With a [focusNode] it takes keyboard and D-pad focus, shown the way every
/// player control shows it, as a white disc with a dark icon.
class PlayerPlayButton extends StatefulWidget {
  const PlayerPlayButton({
    super.key,
    required this.isPlaying,
    required this.onPressed,
    this.size = 60,
    this.focusNode,
    this.onKeyEvent,
    this.onFocusChange,
  });

  final bool isPlaying;
  final VoidCallback? onPressed;
  final double size;
  final FocusNode? focusNode;
  final KeyEventResult Function(FocusNode, KeyEvent)? onKeyEvent;
  final ValueChanged<bool>? onFocusChange;

  @override
  State<PlayerPlayButton> createState() => _PlayerPlayButtonState();
}

class _PlayerPlayButtonState extends State<PlayerPlayButton> {
  bool _hovered = false;
  bool _pressed = false;

  String get _label => widget.isPlaying ? t.videoControls.pauseButton : t.videoControls.playButton;

  @override
  Widget build(BuildContext context) {
    final focusNode = widget.focusNode;
    if (focusNode == null) {
      return Semantics(
        label: _label,
        button: true,
        enabled: widget.onPressed != null,
        onTap: widget.onPressed,
        excludeSemantics: true,
        child: _buildDisc(context),
      );
    }
    return FocusableWrapper(
      focusNode: focusNode,
      onSelect: widget.onPressed,
      onKeyEvent: widget.onKeyEvent,
      onFocusChange: widget.onFocusChange,
      semanticLabel: _label,
      autoScroll: false,
      delegateFocusBorder: true,
      focusScale: FocusTheme.playerControlFocusScale,
      child: Builder(builder: _buildDisc),
    );
  }

  Widget _buildDisc(BuildContext context) {
    final theme = tokens(context);
    final enabled = widget.onPressed != null;
    final focused = CardFocusScope.maybeOf(context) ?? false;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: MousePressAction(
        onPressed: widget.onPressed,
        builder: (context, onTap) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: onTap,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          child: AnimatedScale(
            scale: !enabled
                ? 1
                : _pressed
                ? 0.92
                : _hovered
                ? 1.06
                : 1,
            duration: const Duration(milliseconds: 90),
            curve: Curves.easeOut,
            child: Container(
              width: widget.size,
              height: widget.size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: focused ? Colors.white : null,
                gradient: focused
                    ? null
                    : LinearGradient(
                        begin: Alignment.bottomLeft,
                        end: Alignment.topRight,
                        colors: theme.auroraColors.sublist(1),
                      ),
                border: focused ? null : theme.auroraRim,
                boxShadow: const [playerFocusShadow],
              ),
              alignment: Alignment.center,
              child: AppIcon(
                widget.isPlaying ? Symbols.pause_rounded : Symbols.play_arrow_rounded,
                fill: 1,
                size: widget.size * 0.6,
                color: focused ? Colors.black : theme.onAurora,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
