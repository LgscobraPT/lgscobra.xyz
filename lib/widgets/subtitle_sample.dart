import 'package:flutter/material.dart';

import '../models/subtitle_style.dart';
import '../services/settings_service.dart';
import '../services/subtitle_look.dart';

/// Words drawn in a [SubtitleLook], close to how the player draws them.
class SubtitleSample extends StatelessWidget {
  const SubtitleSample(
    this.text, {
    super.key,
    required this.look,
    required this.unit,
    this.size = usualSize,
    this.maxLines,
  });

  /// The line height the viewer's settings start from, in [unit]s.
  static const double usualSize = 38;

  /// [usualSize], or what the viewer made of it.
  static double sizeIn(SettingsService settings) =>
      settings.read(SettingsService.subtitleFontSize) * settings.read(SettingsService.subtitleScale) / 100;

  final String text;
  final SubtitleLook look;

  /// How much of the screen one part of a picture 720 high takes.
  final double unit;

  /// The height of a line, in [unit]s.
  final double size;
  final int? maxLines;

  /// How tall a line of the usual subtitle font is, for an em of 1. The
  /// typefaces of the styles are made so that it is 1 for them.
  static const double _classicLine = 1.519;

  static Color _color(String hex) {
    final digits = hex.replaceFirst('#', '');
    return Color(int.parse(digits.length == 8 ? digits : 'FF$digits', radix: 16));
  }

  @override
  Widget build(BuildContext context) {
    final style = look.style;
    final classic = style == SubtitleStyle.classic;
    final line = size * unit;
    final base = TextStyle(
      fontFamily: classic ? 'Go Noto Current' : look.fontFamily,
      fontFamilyFallback: const ['Go Noto Current', 'Go Noto Current Hangul'],
      fontSize: classic ? line / _classicLine : line,
      height: classic ? _classicLine : 1,
      leadingDistribution: TextLeadingDistribution.proportional,
      letterSpacing: style.spacing * unit,
      fontWeight: look.bold ? FontWeight.w700 : FontWeight.w400,
      fontStyle: look.italic ? FontStyle.italic : FontStyle.normal,
      decoration: TextDecoration.none,
    );
    Widget words(TextStyle style) => Text(
      text,
      style: style,
      textAlign: TextAlign.center,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.fade,
      softWrap: maxLines != 1,
      textScaler: TextScaler.noScaling,
    );
    // libass softens with a Gaussian of about this width for each step.
    final soft = style.blur == 0 ? null : MaskFilter.blur(BlurStyle.normal, style.blur * 0.85 * unit);
    Widget edge(Color color) => words(
      base.copyWith(
        foreground: Paint()
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 2 * look.outline * unit
          ..maskFilter = soft
          ..color = color,
      ),
    );
    final letters = words(base.copyWith(color: _color(look.textColor)));
    final shadow = _color(style.shadowColor);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: look.hasBox ? _color(look.boxColor).withValues(alpha: look.boxOpacity / 100) : null,
      ),
      child: Padding(
        padding: EdgeInsets.all(look.hasBox ? SubtitleLook.boxPadding * unit : 0),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            if (!look.hasBox && style.shadow > 0)
              ExcludeSemantics(
                child: Transform.translate(
                  offset: Offset(style.shadow, style.shadow) * unit,
                  child: Opacity(
                    opacity: style.shadowOpacity / 100,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        if (look.outline > 0) edge(shadow),
                        words(base.copyWith(color: shadow)),
                      ],
                    ),
                  ),
                ),
              ),
            if (look.outline > 0) ExcludeSemantics(child: edge(_color(look.outlineColor))),
            letters,
          ],
        ),
      ),
    );
  }
}
