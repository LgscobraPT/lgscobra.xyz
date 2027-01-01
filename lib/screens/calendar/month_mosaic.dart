import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../calendar/airing.dart';
import '../../focus/focusable_wrapper.dart';
import '../../i18n/strings.g.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_motion.dart';
import '../../theme/mono_tokens.dart';
import 'airing_cards.dart';
import 'anime_scenes.dart';
import 'calendar_words.dart';
import 'day_picture.dart';

/// A month at a glance: the pictures of what comes, each on its day.
class MonthMosaic extends StatelessWidget {
  const MonthMosaic({
    super.key,
    required this.month,
    required this.today,
    required this.airings,
    required this.scenes,
    required this.onDay,
    this.entryFocus,
    this.onNavigateLeft,
    this.onNavigateUp,
    this.onBack,
  });

  final DateTime month;
  final DateTime today;
  final List<AiringView> airings;
  final AnimeScenes scenes;
  final ValueChanged<DateTime> onDay;
  final FocusNode? entryFocus;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onNavigateUp;
  final VoidCallback? onBack;

  /// The first and the day after the last that the page of [month] shows.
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
        final width = ((constraints.maxWidth - 6 * gap) / 7).floorToDouble();
        // Pictures are wide, but a phone has only room for upright ones.
        final height = (roomy ? width * 9 / 16 : width * 1.42).roundToDouble();
        final weeks = to.difference(from).inDays ~/ 7;
        return Column(
          crossAxisAlignment: .stretch,
          children: [
            Row(
              spacing: gap,
              children: [
                for (var index = 0; index < 7; index++)
                  SizedBox(
                    width: width,
                    child: Text(
                      capital(shortWeekday(DateTime.utc(from.year, from.month, from.day + index))),
                      textAlign: roomy ? TextAlign.start : TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      softWrap: false,
                      style: TextStyle(color: tk.textMuted, fontSize: roomy ? 14 : 12, fontWeight: FontWeight.w600),
                    ),
                  ),
              ],
            ),
            SizedBox(height: roomy ? 10 : 8),
            for (var week = 0; week < weeks; week++)
              Padding(
                padding: EdgeInsets.only(bottom: gap),
                child: Row(
                  spacing: gap,
                  children: [
                    for (var index = 0; index < 7; index++)
                      if (DateTime.utc(from.year, from.month, from.day + week * 7 + index) case final day)
                        SizedBox(
                          width: width,
                          height: height,
                          child: _Day(
                            key: ValueKey(day),
                            day: day,
                            isToday: day == today,
                            isPast: day.isBefore(today),
                            isOutside: day.month != month.month,
                            airings: byDay[day] ?? const [],
                            roomy: roomy,
                            scenes: scenes,
                            focusNode: day == today || (week == 0 && index == 0 && monthOf(today) != month)
                                ? entryFocus
                                : null,
                            onSelect: () => onDay(day),
                            onNavigateLeft: index == 0 ? onNavigateLeft : null,
                            onNavigateUp: week == 0 ? onNavigateUp : null,
                            onBack: onBack,
                          ),
                        ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Day extends StatefulWidget {
  const _Day({
    super.key,
    required this.day,
    required this.isToday,
    required this.isPast,
    required this.isOutside,
    required this.airings,
    required this.roomy,
    required this.scenes,
    required this.onSelect,
    this.focusNode,
    this.onNavigateLeft,
    this.onNavigateUp,
    this.onBack,
  });

  final DateTime day;
  final bool isToday;
  final bool isPast;
  final bool isOutside;
  final List<AiringView> airings;
  final bool roomy;
  final AnimeScenes scenes;
  final VoidCallback onSelect;
  final FocusNode? focusNode;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onNavigateUp;
  final VoidCallback? onBack;

  @override
  State<_Day> createState() => _DayState();
}

class _DayState extends State<_Day> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final airings = widget.airings;
    final roomy = widget.roomy;
    final lit = _hovered || _focused;
    final radius = BorderRadius.circular(roomy ? tk.radiusMd : tk.radiusSm);
    final light = lit
        ? 1.0
        : widget.isOutside
        ? 0.22
        : widget.isPast
        ? 0.56
        : 0.9;
    final rim = widget.isToday
        ? Border.all(color: tk.auroraLine.colors.last, width: 1.5)
        : airings.isEmpty
        ? Border.all(color: tk.text.withValues(alpha: lit ? 0.16 : 0.06))
        : null;
    return FocusableWrapper(
      focusNode: widget.focusNode,
      semanticLabel: [
        if (widget.isToday) t.calendar.today,
        t.calendar.openDay(date: longDay(widget.day)),
        for (final view in airings) view.airing.anime.title,
      ].join(', '),
      borderRadius: roomy ? tk.radiusMd : tk.radiusSm,
      disableScale: true,
      onFocusChange: (focused) => setState(() => _focused = focused),
      onSelect: widget.onSelect,
      onNavigateLeft: widget.onNavigateLeft,
      onNavigateUp: widget.onNavigateUp,
      onBack: widget.onBack,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onSelect,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(border: rim, borderRadius: radius),
            child: ClipRRect(
              borderRadius: radius,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (airings.isNotEmpty)
                    AnimatedOpacity(
                      opacity: light,
                      duration: MonoMotion.fill(context),
                      child: AnimatedScale(
                        scale: lit ? 1.05 : 1,
                        duration: MonoMotion.shape(context),
                        curve: MonoMotion.emphasized,
                        child: _pictures(context),
                      ),
                    ),
                  if (airings.isNotEmpty)
                    // A little too large, or the picture shines through at the edge.
                    Positioned.fill(
                      left: -1,
                      right: -1,
                      bottom: -1,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              tk.bg.withValues(alpha: 0.5),
                              tk.bg.withValues(alpha: 0),
                              tk.bg.withValues(alpha: 0),
                              tk.bg.withValues(alpha: roomy ? 0.88 : 0.3),
                            ],
                            stops: const [0, 0.3, 0.45, 1],
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    left: roomy ? 12 : 6,
                    top: roomy ? 8 : 4,
                    child: Text(
                      '${widget.day.day}',
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(
                        color: tk.text.withValues(
                          alpha: widget.isToday
                              ? 1
                              : widget.isOutside
                              ? 0.28
                              : airings.isEmpty
                              ? 0.42
                              : 0.95,
                        ),
                        fontSize: roomy ? 15 : 13,
                        fontWeight: widget.isToday ? FontWeight.w800 : FontWeight.w700,
                      ),
                    ),
                  ),
                  if (airings.isNotEmpty && roomy)
                    Positioned(left: 12, right: 12, bottom: 8, child: _words(context, lit: lit))
                  else if (airings.length > 1)
                    Positioned(
                      right: 5,
                      bottom: 4,
                      child: Text(
                        '+${airings.length - 1}',
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(color: tk.text, fontSize: 11, fontWeight: FontWeight.w800),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _words(BuildContext context, {required bool lit}) {
    final tk = tokens(context);
    final airings = widget.airings;
    return LayoutBuilder(
      builder: (context, constraints) {
        final lines = constraints.maxWidth > 250 ? 3 : 1;
        final shown = airings.take(airings.length > lines ? math.max(1, lines - 1) : lines);
        final more = airings.length - shown.length;
        final ink = tk.text.withValues(alpha: lit ? 1 : (widget.isPast || widget.isOutside ? 0.5 : 0.85));
        final style = TextStyle(color: ink, fontSize: 13, height: 1.38, fontWeight: FontWeight.w600);
        return Column(
          crossAxisAlignment: .start,
          mainAxisSize: .min,
          children: [
            for (final (index, view) in shown.indexed)
              Row(
                children: [
                  Flexible(
                    child: Text(view.airing.anime.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
                  ),
                  if (more > 0 && lines == 1 && index == 0)
                    Text(' +$more', maxLines: 1, style: style.copyWith(color: tk.textMuted)),
                ],
              ),
            if (more > 0 && lines > 1)
              Text(
                t.calendar.more(n: more),
                maxLines: 1,
                style: style.copyWith(color: tk.textMuted),
              ),
          ],
        );
      },
    );
  }

  /// One picture, or the first ones side by side, each melting into the next.
  Widget _pictures(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final height = constraints.maxHeight;
      final count = math.min(widget.airings.length, width > 300 ? 3 : (widget.roomy ? 2 : 1));
      final part = width / count;
      final melt = count == 1 ? 0.0 : math.min(28.0, part * 0.25);
      return Stack(
        children: [
          for (var index = 0; index < count; index++)
            Positioned(
              left: part * index - (index == 0 ? 0 : melt),
              width: part + (index == 0 ? 0 : melt) + (index == count - 1 ? 0 : melt),
              top: 0,
              bottom: 0,
              child: _melting(
                left: index > 0,
                right: index < count - 1,
                edge: 2 * melt / (part + 2 * melt),
                child: _picture(context, widget.airings[index].airing.anime, part + 2 * melt, height),
              ),
            ),
        ],
      );
    },
  );

  Widget _melting({required bool left, required bool right, required double edge, required Widget child}) =>
      !left && !right
      ? child
      : ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => LinearGradient(
            colors: [
              left ? Colors.transparent : Colors.black,
              Colors.black,
              Colors.black,
              right ? Colors.transparent : Colors.black,
            ],
            stops: [0, edge, 1 - edge, 1],
          ).createShader(bounds),
          child: child,
        );

  Widget _picture(BuildContext context, CalendarAnime anime, double width, double height) {
    // A wide scene where the room is wide as well.
    final scene = width > height * 1.35 ? widget.scenes.of(anime) : null;
    if (scene != null) {
      return SceneImage(scene: scene, width: width, height: height, onLost: () => widget.scenes.lost(anime));
    }
    // As wide as the day it would be cut down to a chest or a pair of legs: it
    // stands to the right, and comes out of its own colour.
    final wide = height * 1.1;
    if (width < wide * 1.2) return CoverImage(cover: anime.cover, width: width, height: height);
    final bg = tokens(context).bg;
    final color = anime.color;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: color == null
              ? [bg, bg]
              : [
                  for (final much in const [0.14, 0.5]) Color.lerp(bg, Color(0xFF000000 | color), much)!,
                ],
        ),
      ),
      child: Align(
        alignment: Alignment.centerRight,
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) =>
              const LinearGradient(colors: [Colors.transparent, Colors.black], stops: [0, 0.55]).createShader(bounds),
          child: CoverImage(cover: anime.cover, width: wide, height: height),
        ),
      ),
    );
  }
}
