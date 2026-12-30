import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../i18n/app_locale_utils.dart';
import '../../../i18n/strings.g.dart';
import '../../../theme/mono_tokens.dart';
import 'person_clock.dart';
import 'person_light.dart';
import 'reveal.dart';

/// Every day of the last year, lit by how much was watched on it. As many
/// weeks as fit.
class PersonYear extends StatefulWidget {
  const PersonYear({super.key, required this.days, required this.tone, this.today});

  /// Those with something in them, first to last.
  final List<({DateTime day, Duration watched})> days;
  final LightTone tone;
  final DateTime? today;

  /// The longest run of days with something in them.
  static int longestRun(List<({DateTime day, Duration watched})> days) {
    var best = 0;
    var run = 0;
    DateTime? last;
    for (final (:day, watched: _) in days) {
      // By the calendar: some days have 23 hours.
      final follows = last != null && DateUtils.isSameDay(DateTime(last.year, last.month, last.day + 1), day);
      run = follows ? run + 1 : 1;
      best = math.max(best, run);
      last = day;
    }
    return best;
  }

  @override
  State<PersonYear> createState() => _PersonYearState();
}

class _PersonYearState extends State<PersonYear> {
  static const _gap = 3.0;

  DateTime? _over;

  late Map<DateTime, Duration> _watched = _read();

  Map<DateTime, Duration> _read() => {for (final day in widget.days) DateUtils.dateOnly(day.day): day.watched};

  @override
  void didUpdateWidget(PersonYear old) {
    super.didUpdateWidget(old);
    if (old.days != widget.days) _watched = _read();
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final locale = LocaleSettings.currentLocale.intlLocaleName;
    final today = DateUtils.dateOnly(widget.today ?? DateTime.now());
    final longest = widget.days.isEmpty ? null : widget.days.reduce((a, b) => b.watched > a.watched ? b : a);
    final run = PersonYear.longestRun(widget.days);
    final day = DateFormat.MMMMd(locale);
    final quiet = TextStyle(color: tk.text.withValues(alpha: 0.7), fontSize: 14.5, height: 1.4);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Whole weeks, Monday at the top, the current one at the end.
        final weeks = math.min(53, math.max(1, (constraints.maxWidth + _gap) ~/ (14 + _gap)));
        final cell = math.min(26.0, (constraints.maxWidth + _gap) / weeks - _gap);
        final monday = DateTime(today.year, today.month, today.day - (today.weekday - 1));
        final first = DateTime(monday.year, monday.month, monday.day - 7 * (weeks - 1));
        DateTime dayAt(int week, int weekday) => DateTime(first.year, first.month, first.day + 7 * week + weekday);
        final size = Size(weeks * (cell + _gap) - _gap, 7 * (cell + _gap) - _gap);
        final over = _over;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 26,
              child: over != null
                  ? Text(
                      _watched[over] == null
                          ? t.people.nothingOn(date: day.format(over))
                          : t.people.onDay(date: day.format(over), time: hoursInWords(_watched[over]!)),
                      style: quiet.copyWith(color: tk.text),
                    )
                  : longest == null
                  ? null
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        [
                          t.people.longestDay(date: day.format(longest.day), time: hoursInWords(longest.watched)),
                          if (run > 1) t.people.inARow(n: run),
                        ].join('  ·  '),
                        maxLines: 1,
                        style: quiet,
                      ),
                    ),
            ),
            const SizedBox(height: 10),
            _buildMonths(context, first, weeks, cell),
            const SizedBox(height: 6),
            Reveal(
              duration: const Duration(milliseconds: 1500),
              builder: (context, shown) {
                void point(Offset at) {
                  final week = at.dx ~/ (cell + _gap);
                  final weekday = at.dy ~/ (cell + _gap);
                  final over = week < 0 || week >= weeks || weekday < 0 || weekday > 6 ? null : dayAt(week, weekday);
                  final known = over == null || over.isAfter(today) ? null : over;
                  if (known != _over) setState(() => _over = known);
                }

                return MouseRegion(
                  onHover: (event) => point(event.localPosition),
                  onExit: (_) => setState(() => _over = null),
                  child: GestureDetector(
                    onTapDown: (details) => point(details.localPosition),
                    child: Semantics(
                      label: t.people.year,
                      child: RepaintBoundary(
                        child: CustomPaint(
                          size: size,
                          painter: _YearPainter(
                            weeks: weeks,
                            cell: cell,
                            gap: _gap,
                            shares: _shares(weeks, dayAt, today),
                            over: over == null
                                ? null
                                : (
                                    week: (DateUtils.dateOnly(over).difference(first).inHours / 24).round() ~/ 7,
                                    weekday: over.weekday - 1,
                                  ),
                            shown: shown,
                            tone: widget.tone,
                            ink: tk.text,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }

  /// For each day, week by week: how much of a long day it was. Null for days
  /// still to come.
  List<double?> _shares(int weeks, DateTime Function(int week, int weekday) dayAt, DateTime today) {
    // One marathon would leave all other days dark.
    final sorted = [for (final day in widget.days) day.watched.inSeconds]..sort();
    final full = sorted.isEmpty ? 1 : math.max(1, sorted[(sorted.length * 0.9).floor().clamp(0, sorted.length - 1)]);
    return [
      for (var week = 0; week < weeks; week++)
        for (var weekday = 0; weekday < 7; weekday++)
          if (dayAt(week, weekday) case final day when !day.isAfter(today))
            math.min(1.0, (_watched[day]?.inSeconds ?? 0) / full)
          else
            null,
    ];
  }

  Widget _buildMonths(BuildContext context, DateTime first, int weeks, double cell) {
    final tk = tokens(context);
    final name = DateFormat.MMM(LocaleSettings.currentLocale.intlLocaleName);
    final starts = <({int week, String name})>[];
    for (var week = 0; week < weeks; week++) {
      final monday = DateTime(first.year, first.month, first.day + 7 * week);
      final before = DateTime(monday.year, monday.month, monday.day - 7);
      if (monday.month == before.month && week > 0) continue;
      // The first month may have only a week or two left.
      if (starts.isNotEmpty && week - starts.last.week < 3) starts.removeLast();
      if (weeks - week > 2) starts.add((week: week, name: name.format(monday)));
    }
    return SizedBox(
      height: 18,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final start in starts)
            Positioned(
              left: start.week * (cell + _gap),
              child: Text(
                start.name,
                style: TextStyle(color: tk.text.withValues(alpha: 0.5), fontSize: 12.5, fontWeight: FontWeight.w500),
              ),
            ),
        ],
      ),
    );
  }
}

class _YearPainter extends CustomPainter {
  _YearPainter({
    required this.weeks,
    required this.cell,
    required this.gap,
    required this.shares,
    required this.over,
    required this.shown,
    required this.tone,
    required this.ink,
  }) : super(repaint: shown);

  final int weeks;
  final double cell;
  final double gap;
  final List<double?> shares;
  final ({int week, int weekday})? over;
  final Animation<double> shown;
  final LightTone tone;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    for (var week = 0; week < weeks; week++) {
      for (var weekday = 0; weekday < 7; weekday++) {
        final share = shares[week * 7 + weekday];
        if (share == null) continue;
        // The light runs over them from the first week to this one.
        final at = (week + weekday * 0.6) / (weeks + 4) * 0.75;
        final come = part(shown.value, at, at + 0.22);
        final flash = math.sin(come * math.pi) * 0.35;
        final middle = Offset(week * (cell + gap) + cell / 2, weekday * (cell + gap) + cell / 2);
        final box = Rect.fromCircle(center: middle, radius: cell / 2 * (0.4 + 0.6 * come));
        final body = RRect.fromRectAndRadius(box, Radius.circular(cell * 0.26));
        canvas.drawRRect(body, Paint()..color = ink.withValues(alpha: 0.07 * come));
        if (share > 0) {
          canvas.drawRRect(
            body,
            Paint()..color = Color.lerp(tone.dim, tone.mark, share)!.withValues(alpha: (0.28 + 0.72 * share) * come),
          );
        }
        if (flash > 0) canvas.drawRRect(body, Paint()..color = tone.mark.withValues(alpha: flash));
        if (over case (week: final overWeek, weekday: final overDay) when overWeek == week && overDay == weekday) {
          canvas.drawRRect(
            body.inflate(1),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2
              ..color = ink,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_YearPainter old) =>
      old.weeks != weeks || old.cell != cell || old.over != over || old.tone != tone || old.shares != shares;
}
