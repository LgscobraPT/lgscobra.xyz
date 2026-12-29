import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../focus/input_mode_tracker.dart';
import '../i18n/strings.g.dart';
import '../theme/aurora.dart';
import '../theme/mono_tokens.dart';
import 'language_reveal.dart';
import 'window_frame.dart';

/// The two languages of the app side by side, EN and PT. A press anywhere on it
/// moves to the other one. In any further language, chosen in the settings,
/// neither is lit and the half that was pressed counts.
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

class _LanguageSwitchState extends State<LanguageSwitch> {
  static const _slide = Duration(milliseconds: 260);

  /// Where the light is heading before the language itself has changed.
  _Side? _heading;
  bool _hovered = false;
  bool _focused = false;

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
    try {
      // The button answers first; the page follows from it.
      if (!still) await Future<void>.delayed(_slide * 0.7);
      if (!mounted) return;
      await LanguageReveal.switchTo(context, target == _Side.english ? AppLocale.en : AppLocale.ptPt);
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
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() => _hovered = false),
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
                          _name('EN', lit: side == _Side.english, duration: duration, tk: tk),
                          _name('PT', lit: side == _Side.portuguese, duration: duration, tk: tk),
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

  Widget _name(String name, {required bool lit, required Duration duration, required MonoTokens tk}) => Expanded(
    child: Center(
      child: AnimatedDefaultTextStyle(
        duration: duration,
        style: DefaultTextStyle.of(context).style.copyWith(
          fontSize: 12,
          height: 1,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
          color: lit ? tk.onAurora : tk.text.withValues(alpha: 0.66),
        ),
        // It has to stay inside its half whatever the text size of the device.
        child: Text(name, maxLines: 1, textScaler: TextScaler.noScaling),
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
