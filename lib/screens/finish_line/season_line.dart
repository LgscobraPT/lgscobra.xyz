import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../i18n/strings.g.dart';
import '../../media/finish_line.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import 'finish_line_labels.dart';

/// The way through a series, a stretch for each season, with the day each of
/// them ends below it and a chequered mark where the last one does.
class SeasonLine extends StatelessWidget {
  const SeasonLine({super.key, required this.line, required this.today});

  final FinishLine line;
  final DateTime today;

  static const _bar = 6.0;
  static const _gap = 4.0;
  static const _mark = Size(8, 16);
  static const _markGap = 6.0;

  /// A lone season is told by its episodes, while there is room for them.
  static const _mostEpisodes = 40;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final seasons = line.seasons;
    final lone = seasons.length == 1 ? seasons.single : null;
    final stretches = lone != null && lone.episodes <= _mostEpisodes
        ? [for (var i = 0; i < lone.episodes; i++) (size: 1, done: i < lone.done ? 1 : 0)]
        : [for (final season in seasons) (size: season.episodes, done: season.done)];
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final room = constraints.maxWidth - _mark.width - _markGap;
          final gap = math.min(_gap, room / stretches.length / 3);
          final total = stretches.fold(0, (sum, stretch) => sum + stretch.size);
          final unit = (room - gap * (stretches.length - 1)) / total;
          final starts = <double>[];
          var x = 0.0;
          for (final stretch in stretches) {
            starts.add(x);
            x += stretch.size * unit + gap;
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: _mark.height,
                child: Stack(
                  children: [
                    for (final (index, stretch) in stretches.indexed)
                      Positioned(
                        left: starts[index],
                        width: stretch.size * unit,
                        top: (_mark.height - _bar) / 2,
                        height: _bar,
                        child: _Stretch(done: stretch.done / stretch.size, tokens: tk),
                      ),
                    Positioned(
                      right: 0,
                      width: _mark.width,
                      height: _mark.height,
                      child: CustomPaint(painter: _ChequeredPainter(tk.text)),
                    ),
                  ],
                ),
              ),
              if (seasons.length > 1) ...[
                const SizedBox(height: 6),
                _SeasonNames(seasons: seasons, starts: starts, width: constraints.maxWidth, today: today),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Stretch extends StatelessWidget {
  const _Stretch({required this.done, required this.tokens});

  final double done;
  final MonoTokens tokens;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(SeasonLine._bar / 2),
    child: ColoredBox(
      color: tokens.text.withValues(alpha: 0.16),
      child: done == 0
          ? null
          : TweenAnimationBuilder<double>(
              tween: Tween(end: done),
              duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : tokens.expressive,
              curve: Easing.emphasizedDecelerate,
              builder: (context, done, child) =>
                  FractionallySizedBox(alignment: Alignment.centerLeft, widthFactor: done, child: child),
              child: DecoratedBox(decoration: BoxDecoration(gradient: tokens.auroraLine)),
            ),
    ),
  );
}

/// The seasons by name, each where it begins. Those without room are left
/// out, but never the last.
class _SeasonNames extends StatelessWidget {
  const _SeasonNames({required this.seasons, required this.starts, required this.width, required this.today});

  final List<SeasonStretch> seasons;
  final List<double> starts;
  final double width;
  final DateTime today;

  static const _apart = 14.0;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
    final base = DefaultTextStyle.of(context).style.copyWith(fontSize: 12.5, height: 1.35);
    final current = seasons.indexWhere((season) => !season.isDone);

    TextSpan label(int index, {required bool full}) {
      final SeasonStretch(:season, :endsOn) = seasons[index];
      final name = season == null
          ? ''
          : full
          ? t.common.seasonNumber(number: season)
          : 'S$season';
      return TextSpan(
        style: base,
        children: [
          TextSpan(
            text: name,
            style: TextStyle(color: index == current ? tk.text : tk.textMuted, fontWeight: FontWeight.w600),
          ),
          if (endsOn != null)
            TextSpan(
              text: '\n${full ? longDay(endsOn, today) : shortDay(endsOn, today)}',
              style: TextStyle(color: tk.textMuted),
            ),
        ],
      );
    }

    List<double> widthsOf({required bool full}) => [
      for (var index = 0; index < seasons.length; index++) _measure(context, label(index, full: full), scaler),
    ];

    var full = true;
    var widths = widthsOf(full: true);
    var shown = _placed(widths);
    if (shown.length < seasons.length) {
      full = false;
      widths = widthsOf(full: false);
      shown = _placed(widths);
    }
    final lines = seasons.any((season) => season.endsOn != null) ? 2 : 1;
    return SizedBox(
      height: scaler.scale(base.fontSize!) * base.height! * lines + 1,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final MapEntry(key: index, value: x) in shown.entries)
            Positioned(
              left: x,
              child: Text.rich(label(index, full: full), textScaler: scaler, softWrap: false),
            ),
        ],
      ),
    );
  }

  static double _measure(BuildContext context, TextSpan label, TextScaler scaler) {
    final painter = TextPainter(text: label, textDirection: Directionality.of(context), textScaler: scaler)..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  /// Where the labels that fit begin, by season.
  Map<int, double> _placed(List<double> widths) {
    final last = seasons.length - 1;
    final lastX = math.max(0.0, math.min(starts[last], width - widths[last]));
    final placed = <int, double>{};
    var taken = 0.0;
    for (var index = 0; index < last; index++) {
      if (starts[index] < taken || starts[index] + widths[index] + _apart > lastX) continue;
      placed[index] = starts[index];
      taken = starts[index] + widths[index] + _apart;
    }
    placed[last] = lastX;
    return placed;
  }
}

class _ChequeredPainter extends CustomPainter {
  const _ChequeredPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.width / 2;
    final light = Paint()..color = color;
    final dark = Paint()..color = color.withValues(alpha: 0.22);
    for (var row = 0; row * side < size.height; row++) {
      for (var column = 0; column < 2; column++) {
        canvas.drawRect(Rect.fromLTWH(column * side, row * side, side, side), (row + column).isEven ? light : dark);
      }
    }
  }

  @override
  bool shouldRepaint(_ChequeredPainter old) => old.color != color;
}
