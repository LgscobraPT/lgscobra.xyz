import 'package:flutter/material.dart';

import '../../i18n/strings.g.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import 'airing_cards.dart';
import 'calendar_words.dart';

/// A day as the head of what happens on it.
class DayHead extends StatelessWidget {
  const DayHead({super.key, required this.day, required this.isToday, this.isPast = false});

  final DateTime day;
  final bool isToday;
  final bool isPast;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final ink = isToday ? tk.onAurora : tk.text.withValues(alpha: isPast ? 0.5 : 0.9);
    return Semantics(
      header: true,
      label: [if (isToday) t.calendar.today, longDay(day)].join(', '),
      excludeSemantics: true,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: isToday ? 14 : 2, vertical: 6),
          decoration: isToday
              ? BoxDecoration(gradient: tk.aurora, border: tk.auroraRim, borderRadius: BorderRadius.circular(20))
              : null,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: isToday ? t.calendar.today : shortWeekday(day)),
                TextSpan(
                  text: '  ${day.day}',
                  style: TextStyle(
                    color: ink.withValues(alpha: ink.a * 0.62),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: ink, fontSize: 15, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
  }
}

/// A week side by side, a column for each day.
class WeekBoard extends StatelessWidget {
  const WeekBoard({
    super.key,
    required this.monday,
    required this.today,
    required this.airings,
    this.entryFocus,
    this.onNavigateLeft,
    this.onNavigateUp,
    this.onBack,
  });

  /// Under this width seven covers side by side are too small to enjoy.
  static const minWidth = 960.0;
  static const _gap = 16.0;

  final DateTime monday;
  final DateTime today;
  final List<AiringView> airings;

  /// Goes to the first card of today, or to the nearest after it. The keys
  /// would pass by the week where the column they come along is empty.
  final FocusNode? entryFocus;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onNavigateUp;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - 6 * _gap) / 7;
        final todayIndex = today.difference(monday).inDays;
        return Stack(
          children: [
            // Light falls on the column of today.
            if (todayIndex >= 0 && todayIndex < 7)
              Positioned(
                left: todayIndex * (width + _gap) - 10,
                width: width + 20,
                top: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(tk.radiusLg),
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        tk.auroraLight.withValues(alpha: tk.auroraLight.a * 0.75),
                        tk.auroraLight.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                crossAxisAlignment: .start,
                children: [
                  for (var index = 0; index < 7; index++) ...[
                    if (index > 0) const SizedBox(width: _gap),
                    SizedBox(width: width, child: _column(context, index)),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  AiringView? get _entry =>
      airings.where((view) => !view.airing.day.isBefore(today)).firstOrNull ?? airings.firstOrNull;

  Widget _column(BuildContext context, int index) {
    final tk = tokens(context);
    final day = DateTime.utc(monday.year, monday.month, monday.day + index);
    final here = [
      for (final view in airings)
        if (view.airing.day == day) view,
    ];
    return Column(
      crossAxisAlignment: .stretch,
      mainAxisSize: .min,
      children: [
        DayHead(day: day, isToday: day == today, isPast: day.isBefore(today)),
        const SizedBox(height: 10),
        Container(height: 1, color: tk.text.withValues(alpha: 0.1)),
        const SizedBox(height: 14),
        for (final (row, view) in here.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 22),
            child: AiringPosterCard(
              key: ValueKey(view.airing.key),
              view: view,
              focusNode: view == _entry ? entryFocus : null,
              onNavigateLeft: index == 0 ? onNavigateLeft : null,
              onNavigateUp: row == 0 ? onNavigateUp : null,
              onBack: onBack,
            ),
          ),
      ],
    );
  }
}

/// A week from top to bottom, for narrow windows. Days with nothing are left
/// out, but for today. The week that is now starts at today, and the days gone
/// by follow at the end.
class WeekList extends StatelessWidget {
  const WeekList({
    super.key,
    required this.monday,
    required this.today,
    required this.airings,
    this.keyOf,
    this.onNavigateLeft,
    this.onBack,
  });

  final DateTime monday;
  final DateTime today;
  final List<AiringView> airings;

  /// Lets the page scroll to a day.
  final Key? Function(DateTime day)? keyOf;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final todayIndex = today.difference(monday).inDays;
    final gone = todayIndex > 0 && todayIndex < 7 ? todayIndex : 0;
    final before = [for (var index = 0; index < gone; index++) ?_day(context, index)];
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        for (var index = gone; index < 7; index++) ?_day(context, index),
        if (before.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 12),
            child: Text(
              t.calendar.earlierThisWeek,
              style: TextStyle(color: tk.text, fontSize: 19, fontWeight: FontWeight.w700),
            ),
          ),
          ...before,
        ],
      ],
    );
  }

  Widget? _day(BuildContext context, int index) {
    final tk = tokens(context);
    final day = DateTime.utc(monday.year, monday.month, monday.day + index);
    final here = [
      for (final view in airings)
        if (view.airing.day == day) view,
    ];
    if (here.isEmpty && day != today) return null;
    return Padding(
      key: keyOf?.call(day),
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          Row(
            children: [
              DayHead(day: day, isToday: day == today, isPast: day.isBefore(today)),
              const SizedBox(width: 12),
              Expanded(child: Container(height: 1, color: tk.text.withValues(alpha: 0.1))),
            ],
          ),
          const SizedBox(height: 4),
          if (here.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 2),
              child: Text(t.calendar.quietToday, style: TextStyle(color: tk.textMuted, fontSize: 14)),
            ),
          for (final view in here)
            AiringRow(key: ValueKey(view.airing.key), view: view, onNavigateLeft: onNavigateLeft, onBack: onBack),
        ],
      ),
    );
  }
}
