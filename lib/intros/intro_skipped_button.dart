import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show KeyDownEvent, LogicalKeyboardKey;
import 'package:material_symbols_icons/symbols.dart';

import '../focus/focusable_wrapper.dart';
import '../i18n/strings.g.dart';
import '../theme/mono_tokens.dart';
import '../widgets/app_icon.dart';

/// Says that the app skipped the intro, and takes the viewer back to it. A
/// line along the bottom shows how long it still stands there.
class IntroSkippedButton extends StatelessWidget {
  const IntroSkippedButton({
    super.key,
    required this.stays,
    required this.focusNode,
    required this.onWatch,
    required this.onFocusDown,
  });

  final Duration stays;
  final FocusNode focusNode;
  final VoidCallback onWatch;
  final VoidCallback onFocusDown;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(tokens(context).radiusSm);
    return FocusableWrapper(
      focusNode: focusNode,
      onSelect: onWatch,
      borderRadius: tokens(context).radiusSm,
      autoScroll: false,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowDown) {
          onFocusDown();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Material(
        color: const Color(0xE6101216),
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onWatch,
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      t.videoControls.introSkipped,
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 15),
                    ),
                    const SizedBox(width: 16),
                    const AppIcon(Symbols.replay_rounded, fill: 1, color: Colors.white, size: 19),
                    const SizedBox(width: 6),
                    Text(
                      t.videoControls.watchIntro,
                      style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 2,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 1, end: 0),
                  duration: stays,
                  builder: (context, left, _) => FractionallySizedBox(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: left,
                    child: ColoredBox(color: Theme.of(context).colorScheme.primary),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Stands over the skip button while an intro plays that the app would have
/// skipped, had it not been new.
class NewIntroLabel extends StatelessWidget {
  const NewIntroLabel({super.key});

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xCC101216),
      borderRadius: BorderRadius.circular(tokens(context).radiusSm),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(8, 5, 10, 5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(Symbols.music_note_rounded, fill: 1, color: Theme.of(context).colorScheme.primary, size: 16),
          const SizedBox(width: 4),
          Text(
            t.videoControls.newIntro,
            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    ),
  );
}
