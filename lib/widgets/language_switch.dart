import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../focus/input_mode_tracker.dart';
import '../i18n/strings.g.dart';
import '../theme/aurora.dart';
import '../theme/mono_tokens.dart';
import 'language_flag.dart';
import 'language_reveal.dart';
import 'window_frame.dart';

/// The two languages of the app side by side, as the flags of the United Kingdom
/// and Portugal. A press anywhere on it moves to the other one. In any further
/// language, chosen in the settings, neither is lit and the half that was
/// pressed counts.
class LanguageSwitch extends StatefulWidget {
  const LanguageSwitch({super.key, this.focusNode, this.onKeyEvent});

  final FocusNode? focusNode;
  final KeyEventResult Function(KeyEvent event)? onKeyEvent;

  static const double width = 2 * _half + 2 * _rim;
  static const double height = 30;
  static const double _half = 33;
  static const double _rim = 3;

  @override
  State<LanguageSwitch> createState() => _LanguageSwitchState();
}

/// [LanguageSwitch] in the top left corner of a page without a navigation bar,
/// for a [Stack] that fills the window.
class LanguageSwitchCorner extends StatelessWidget {
  const LanguageSwitchCorner({super.key});

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context);
    // On a computer it stands where the navigation bar has it, inside the
    // window's own bar, so it keeps its place from the first page on.
    return Positioned(
      top: WindowFrame.enabled ? 19 : inset.top + 12,
      left: WindowFrame.enabled ? 28 : inset.left + 16,
      child: const LanguageSwitch(),
    );
  }
}

enum _Side { english, portuguese }

class _LanguageSwitchState extends State<LanguageSwitch> with TickerProviderStateMixin {
  static const _slide = Duration(milliseconds: 260);

  /// One flutter for each flag: when it is pointed at, and when it is chosen.
  late final Map<_Side, AnimationController> _wind = {
    for (final side in _Side.values)
      side: AnimationController(vsync: this, duration: const Duration(milliseconds: 1100)),
  };

  /// Where the light is heading before the language itself has changed.
  _Side? _heading;
  bool _hovered = false;
  bool _focused = false;

  @override
  void dispose() {
    for (final wind in _wind.values) {
      wind.dispose();
    }
    super.dispose();
  }

  void _flutter(_Side side) {
    if (MediaQuery.disableAnimationsOf(context)) return;
    unawaited(
      _wind[side]!.forward(from: 0).orCancel.catchError((Object _) {}, test: (error) => error is TickerCanceled),
    );
  }

  void _hover(bool hovered) {
    setState(() => _hovered = hovered);
    if (!hovered || _heading != null) return;
    // The one a press leads to.
    switch (_sideOf(LocaleSettings.currentLocale)) {
      case _Side.english:
        _flutter(_Side.portuguese);
      case _Side.portuguese:
        _flutter(_Side.english);
      case null:
        _Side.values.forEach(_flutter);
    }
  }

  static _Side? _sideOf(AppLocale locale) => switch (locale) {
    AppLocale.en => _Side.english,
    AppLocale.ptPt || AppLocale.pt => _Side.portuguese,
    _ => null,
  };

  Future<void> _press(_Side pressed) async {
    if (_heading != null) return;
    final target = switch (_sideOf(LocaleSettings.currentLocale)) {
      _Side.english => _Side.portuguese,
      _Side.portuguese => _Side.english,
      null => pressed,
    };
    final still = MediaQuery.disableAnimationsOf(context);
    setState(() => _heading = target);
    _flutter(target);
    try {
      // The button answers first; the page follows from it.
      if (!still) await Future<void>.delayed(_slide * 0.7);
      if (!mounted) return;
      await LanguageReveal.switchTo(
        context,
        target == _Side.english ? AppLocale.en : AppLocale.ptPt,
        corners: const Radius.circular(LanguageSwitch.height / 2),
      );
    } finally {
      if (mounted) setState(() => _heading = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final side = _heading ?? _sideOf(LocaleSettings.currentLocale);
    final duration = MediaQuery.disableAnimationsOf(context) ? Duration.zero : _slide;
    final ring = _focused && InputModeTracker.isKeyboardMode(context);
    const radius = BorderRadius.all(Radius.circular(LanguageSwitch.height / 2));

    return Tooltip(
      message: t.cinema.switchLanguage,
      child: Semantics(
        button: true,
        label: t.cinema.switchLanguage,
        value: switch (side) {
          _Side.english => 'English',
          _Side.portuguese => 'Português',
          null => null,
        },
        excludeSemantics: true,
        onTap: () => unawaited(_press(_Side.english)),
        child: Focus(
          focusNode: widget.focusNode,
          onFocusChange: (value) => setState(() => _focused = value),
          onKeyEvent: (_, event) => _handleKey(event),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => _hover(true),
            onExit: (_) => _hover(false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) => unawaited(
                _press(details.localPosition.dx < LanguageSwitch.width / 2 ? _Side.english : _Side.portuguese),
              ),
              child: AnimatedContainer(
                duration: tk.normal,
                width: LanguageSwitch.width,
                height: LanguageSwitch.height,
                decoration: BoxDecoration(
                  color: tk.text.withValues(alpha: _hovered ? 0.18 : 0.10),
                  borderRadius: radius,
                ),
                foregroundDecoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(
                    color: ring ? tk.text : tk.text.withValues(alpha: _hovered ? 0.30 : 0.14),
                    width: ring ? 2 : 1,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(LanguageSwitch._rim),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      AnimatedAlign(
                        duration: duration,
                        curve: Curves.easeInOutCubicEmphasized,
                        alignment: side == _Side.portuguese ? Alignment.centerRight : Alignment.centerLeft,
                        child: AnimatedOpacity(
                          duration: duration,
                          opacity: side == null ? 0 : 1,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: tk.aurora,
                              border: tk.auroraRim,
                              borderRadius: radius,
                              boxShadow: [BoxShadow(color: tk.auroraColors[1].withValues(alpha: 0.45), blurRadius: 10)],
                            ),
                            child: const SizedBox(width: LanguageSwitch._half, height: double.infinity),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          _flag(_Side.english, side: side, duration: duration),
                          _flag(_Side.portuguese, side: side, duration: duration),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _flag(_Side which, {required _Side? side, required Duration duration}) => Expanded(
    child: Center(
      child: _LitFlag(
        flag: which == _Side.english ? LanguageFlag.unitedKingdom : LanguageFlag.portugal,
        wind: _wind[which]!,
        // The other one wakes a little under the mouse: that is where a press leads.
        light: which == side || side == null
            ? 1
            : _hovered
            ? 0.6
            : 0,
        duration: duration,
      ),
    ),
  );

  KeyEventResult _handleKey(KeyEvent event) {
    final activates =
        event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.select ||
        event.logicalKey == LogicalKeyboardKey.gameButtonA ||
        event.logicalKey == LogicalKeyboardKey.space;
    if (!activates) return widget.onKeyEvent?.call(event) ?? KeyEventResult.ignored;
    if (event is KeyDownEvent) unawaited(_press(_Side.english));
    return KeyEventResult.handled;
  }
}

class _LitFlag extends ImplicitlyAnimatedWidget {
  const _LitFlag({required this.flag, required this.wind, required this.light, required super.duration});

  final LanguageFlag flag;
  final Animation<double> wind;
  final double light;

  @override
  ImplicitlyAnimatedWidgetState<_LitFlag> createState() => _LitFlagState();
}

class _LitFlagState extends ImplicitlyAnimatedWidgetState<_LitFlag> {
  Tween<double>? _light;

  @override
  void forEachTween(TweenVisitor<dynamic> visitor) =>
      _light = visitor(_light, widget.light, (value) => Tween<double>(begin: value as double)) as Tween<double>?;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: LanguageFlagPainter.size,
    painter: LanguageFlagPainter(flag: widget.flag, wind: widget.wind, lit: _light!.animate(animation)),
  );
}
