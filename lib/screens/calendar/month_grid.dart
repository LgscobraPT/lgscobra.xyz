import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../calendar/airing.dart';
import '../../focus/focusable_wrapper.dart';
import '../../i18n/strings.g.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../watchlist/wanted_title.dart';
import 'airing_cards.dart';
import 'calendar_words.dart';

/// A month at a glance: what comes on each day as small covers.
class MonthGrid extends StatelessWidget {
  const MonthGrid({
    super.key,
    required this.month,
    required this.today,
    required this.airings,
    required this.onDay,
    this.onNavigateLeft,
    this.onNavigateUp,
    this.onBack,
  });

  final DateTime month;
  final DateTime today;
  final List<AiringView> airings;
  final ValueChanged<DateTime> onDay;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onNavigateUp;
  final VoidCallback? onBack;

  /// The first and the day after the last that the grid of [month] shows.
  static ({DateTime from, DateTime to}) daysOf(DateTime month) {
    final last = DateTime.utc(month.year, month.month + 1, 0);
    final lastWeek = weekOf(last);
    return (from: weekOf(month), to: DateTime.utc(lastWeek.year, lastWeek.month, lastWeek.day + 7));
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final (:from, :to) = daysOf(month);
    final byDay = <DateTime, List<AiringView>>{};
    for (final view in airings) {
      (byDay[view.airing.day] ??= []).add(view);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final roomy = constraints.maxWidth >= 720;
        final gap = roomy ? 8.0 : 4.0;
        final width = (constraints.maxWidth - 6 * gap) / 7;
        final weeks = to.difference(from).inDays ~/ 7;
        final cover = roomy ? math.min(56.0, (width - 20 - 8) / 2) : width - 14;
        final height = 30 + cover * 1.5 + (roomy ? 14 : 10);
        return Column(
          crossAxisAlignment: .stretch,
          children: [
            Row(
              children: [
                for (var index = 0; index < 7; index++) ...[
                  if (index > 0) SizedBox(width: gap),
                  SizedBox(
                    width: width,
                    child: Padding(
                      padding: EdgeInsets.only(left: roomy ? 10 : 0),
                      child: Text(
                        shortWeekday(DateTime.utc(from.year, from.month, from.day + index)),
                        textAlign: roomy ? TextAlign.start : TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        softWrap: false,
                        style: TextStyle(color: tk.textMuted, fontSize: roomy ? 13 : 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            for (var week = 0; week < weeks; week++)
              Padding(
                padding: EdgeInsets.only(bottom: gap),
                child: Row(
                  children: [
                    for (var index = 0; index < 7; index++) ...[
                      if (index > 0) SizedBox(width: gap),
                      if (DateTime.utc(from.year, from.month, from.day + week * 7 + index) case final day)
                        SizedBox(
                          width: width,
                          height: height,
                          child: _Day(
                            day: day,
                            isToday: day == today,
                            isOutside: day.month != month.month,
                            airings: byDay[day] ?? const [],
                            cover: cover,
                            roomy: roomy,
                            onSelect: () => onDay(day),
                            onNavigateLeft: index == 0 ? onNavigateLeft : null,
                            onNavigateUp: week == 0 ? onNavigateUp : null,
                            onBack: onBack,
                          ),
                        ),
                    ],
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Day extends StatelessWidget {
  const _Day({
    required this.day,
    required this.isToday,
    required this.isOutside,
    required this.airings,
    required this.cover,
    required this.roomy,
    required this.onSelect,
    this.onNavigateLeft,
    this.onNavigateUp,
    this.onBack,
  });

  final DateTime day;
  final bool isToday;
  final bool isOutside;
  final List<AiringView> airings;
  final double cover;
  final bool roomy;
  final VoidCallback onSelect;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onNavigateUp;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final side = roomy ? 10.0 : 7.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final room = constraints.maxWidth - 2 * side;
        var fits = math.max(1, ((room + 6) / (cover + 6)).floor());
        // The number of those left out stands where the last cover would.
        if (airings.length > fits && fits > 1) fits--;
        final shown = airings.take(fits).toList();
        final more = airings.length - shown.length;
        return Opacity(
          opacity: isOutside ? 0.38 : 1,
          child: FocusableWrapper(
            semanticLabel: [
              t.calendar.openDay(date: longDay(day)),
              for (final view in airings) view.airing.anime.title,
            ].join(', '),
            borderRadius: tk.radiusSm,
            disableScale: true,
            onSelect: onSelect,
            onNavigateLeft: onNavigateLeft,
            onNavigateUp: onNavigateUp,
            onBack: onBack,
            child: WantedHover(
              onTap: onSelect,
              fill: true,
              // Not a container: that one takes the border out of the room for
              // the covers, and today would be too narrow for its own.
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: isToday ? tk.aurora : null,
                  color: isToday ? null : tk.text.withValues(alpha: airings.isEmpty ? 0.018 : 0.045),
                  border: isToday ? tk.auroraRim ?? Border.all(color: tk.accent) : null,
                  borderRadius: BorderRadius.circular(tk.radiusSm),
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(side, 6, side, 0),
                  child: Column(
                    crossAxisAlignment: .start,
                    children: [
                      SizedBox(
                        height: 22,
                        child: Row(
                          children: [
                            Text(
                              '${day.day}',
                              textScaler: TextScaler.noScaling,
                              style: TextStyle(
                                color: isToday ? tk.onAurora : tk.text.withValues(alpha: airings.isEmpty ? 0.45 : 0.9),
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (!roomy && more > 0)
                              Expanded(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerRight,
                                  child: _more(tk, more),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Row(
                        children: [
                          for (final (index, view) in shown.indexed)
                            Padding(
                              padding: EdgeInsets.only(left: index == 0 ? 0 : 6),
                              child: SizedBox(width: cover, height: cover * 1.5, child: _small(context, view)),
                            ),
                          if (roomy && more > 0) Expanded(child: Center(child: _more(tk, more))),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _small(BuildContext context, AiringView view) {
    final picture = AnimeCover(
      anime: view.airing.anime,
      radius: tokens(context).radiusXs,
      faded: view.isOut && !view.onServer,
    );
    if (!roomy) return picture;
    return Tooltip(
      message: [
        view.airing.anime.title,
        [episodesOf(view.airing), if (view.airing.hasHour) view.clock.hour(context, view.airing.at)].join(' · '),
      ].join('\n'),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(onTap: view.onOpen, child: picture),
      ),
    );
  }

  Widget _more(MonoTokens tk, int count) => Text(
    '+$count',
    semanticsLabel: t.calendar.more(n: count),
    textScaler: TextScaler.noScaling,
    style: TextStyle(color: tk.textMuted, fontSize: roomy ? 13 : 11, fontWeight: FontWeight.w700),
  );
}
