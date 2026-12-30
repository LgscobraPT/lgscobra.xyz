import 'dart:async';

import 'package:flutter/material.dart';

import '../focus/card_focus_scope.dart';
import '../focus/focusable_wrapper.dart';
import '../focus/input_mode_tracker.dart';
import '../i18n/strings.g.dart';
import '../theme/aurora.dart';
import '../theme/mono_tokens.dart';
import 'language_flag.dart';
import 'language_reveal.dart';

/// The two languages of the app side by side, each under its own flag. The one
/// in use is lit; pressing the other changes the app in place. In any further
/// language, chosen in the settings, neither is lit.
class LanguageChoice extends StatefulWidget {
  const LanguageChoice({super.key, this.height = 64});

  final double height;

  static const double _radius = 22;
  static const double _rim = 4;

  @override
  State<LanguageChoice> createState() => _LanguageChoiceState();
}

enum _Language {
  english('English', AppLocale.en, LanguageFlag.unitedKingdom),
  portuguese('Português', AppLocale.ptPt, LanguageFlag.portugal);

  const _Language(this.label, this.locale, this.flag);

  /// In the language itself, whatever the app is in.
  final String label;
  final AppLocale locale;
  final LanguageFlag flag;

  static _Language? get current => switch (LocaleSettings.currentLocale) {
    AppLocale.en => english,
    AppLocale.ptPt || AppLocale.pt => portuguese,
    _ => null,
  };
}

class _LanguageChoiceState extends State<LanguageChoice> with TickerProviderStateMixin {
  static const _slide = Duration(milliseconds: 320);

  /// One flutter for each flag: when it comes up, is pointed at or is chosen.
  late final Map<_Language, AnimationController> _wind = {
    for (final language in _Language.values)
      language: AnimationController(vsync: this, duration: const Duration(milliseconds: 1700)),
  };

  /// Where the light is heading before the language itself has changed.
  _Language? _heading;

  @override
  void initState() {
    super.initState();
    if (LanguageFlag.values.any((flag) => flag.cloth == null)) {
      unawaited(
        LanguageFlag.weave().then((_) {
          if (mounted) setState(() {});
        }),
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _flutter(_Language.current);
    });
  }

  @override
  void dispose() {
    for (final wind in _wind.values) {
      wind.dispose();
    }
    super.dispose();
  }

  void _flutter(_Language? language) {
    final wind = _wind[language];
    if (wind == null || wind.isAnimating || MediaQuery.disableAnimationsOf(context)) return;
    unawaited(wind.forward(from: 0).orCancel.catchError((Object _) {}, test: (error) => error is TickerCanceled));
  }

  Future<void> _choose(_Language language) async {
    if (_heading != null) return;
    _flutter(language);
    if (language == _Language.current) return;
    final still = MediaQuery.disableAnimationsOf(context);
    setState(() => _heading = language);
    try {
      // The choice answers first; the page follows from it.
      if (!still) await Future<void>.delayed(_slide * 0.7);
      if (!mounted) return;
      await LanguageReveal.switchTo(context, language.locale, corners: const Radius.circular(LanguageChoice._radius));
    } finally {
      if (mounted) setState(() => _heading = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final chosen = _heading ?? _Language.current;
    final duration = MediaQuery.disableAnimationsOf(context) ? Duration.zero : _slide;
    const inner = BorderRadius.all(Radius.circular(LanguageChoice._radius - LanguageChoice._rim));

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: t.settings.language,
      child: Container(
        height: widget.height,
        padding: const EdgeInsets.all(LanguageChoice._rim),
        decoration: BoxDecoration(
          color: tk.text.withValues(alpha: 0.055),
          borderRadius: BorderRadius.circular(LanguageChoice._radius),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedAlign(
              duration: duration,
              curve: Curves.easeInOutCubicEmphasized,
              alignment: chosen == _Language.portuguese ? Alignment.centerRight : Alignment.centerLeft,
              child: AnimatedOpacity(
                duration: duration,
                opacity: chosen == null ? 0 : 1,
                child: FractionallySizedBox(
                  widthFactor: 0.5,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: tk.aurora,
                      borderRadius: inner,
                      boxShadow: [BoxShadow(color: tk.auroraColors[1].withValues(alpha: 0.45), blurRadius: 14)],
                    ),
                  ),
                ),
              ),
            ),
            Row(
              children: [
                for (final language in _Language.values)
                  Expanded(
                    child: _Option(
                      language: language,
                      chosen: language == chosen,
                      wind: _wind[language]!,
                      duration: duration,
                      radius: inner,
                      onPointed: () => _flutter(language),
                      onTap: () => unawaited(_choose(language)),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Option extends StatefulWidget {
  const _Option({
    required this.language,
    required this.chosen,
    required this.wind,
    required this.duration,
    required this.radius,
    required this.onPointed,
    required this.onTap,
  });

  final _Language language;
  final bool chosen;
  final Animation<double> wind;
  final Duration duration;
  final BorderRadius radius;

  /// By the mouse, or by the focus of keys and remotes.
  final VoidCallback onPointed;
  final VoidCallback onTap;

  @override
  State<_Option> createState() => _OptionState();
}

class _OptionState extends State<_Option> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final chosen = widget.chosen;
    final lit = _hovered || (_focused && InputModeTracker.isKeyboardMode(context));
    return FocusableWrapper(
      disableScale: true,
      delegateFocusBorder: true,
      descendantsAreFocusable: false,
      semanticLabel: widget.language.label,
      checked: chosen,
      onSelect: widget.onTap,
      onFocusChange: (focused) {
        setState(() => _focused = focused);
        if (focused && InputModeTracker.isKeyboardMode(context)) widget.onPointed();
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) {
          setState(() => _hovered = true);
          widget.onPointed();
        },
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: CardFocusBorder(
            borderRadii: widget.radius,
            // The other one lies close by and would cover an outer ring.
            strokeAlign: BorderSide.strokeAlignInside,
            child: AnimatedContainer(
              duration: widget.duration,
              foregroundDecoration: BoxDecoration(borderRadius: widget.radius, border: chosen ? tk.auroraRim : null),
              child: ClipRRect(
                borderRadius: widget.radius,
                child: LayoutBuilder(
                  builder: (context, box) {
                    final flag = LanguageFlagPainter.widthFor(box.maxHeight);
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        RepaintBoundary(
                          child: _LitFlag(
                            flag: widget.language.flag,
                            wind: widget.wind,
                            light: chosen
                                ? 1
                                : lit
                                ? 0.6
                                : 0,
                            duration: widget.duration,
                          ),
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: EdgeInsets.only(left: flag * 0.86, right: 10),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: AnimatedDefaultTextStyle(
                                duration: widget.duration,
                                style: DefaultTextStyle.of(context).style.copyWith(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: chosen
                                      ? tk.onAurora
                                      : lit
                                      ? tk.text
                                      : tk.textMuted,
                                ),
                                child: Text(widget.language.label, maxLines: 1),
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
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
    painter: LanguageFlagPainter(flag: widget.flag, wind: widget.wind, lit: _light!.animate(animation)),
  );
}
