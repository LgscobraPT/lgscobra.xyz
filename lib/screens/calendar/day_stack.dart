import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../focus/focusable_wrapper.dart';
import '../../i18n/strings.g.dart';
import '../../theme/mono_motion.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/media_image_helper.dart';
import '../../widgets/optimized_media_image.dart';
import 'airing_cards.dart';
import 'anime_scenes.dart';
import 'calendar_words.dart';
import 'day_picture.dart';
import 'day_schedule.dart';
import 'week_wall.dart';

/// The week from top to bottom, for narrow windows: each day a strip of its
/// picture, and the one that was tapped open. Days with nothing are left out,
/// but for today. The week that is now starts at today, and the days gone by
/// follow at the end.
class DayStack extends StatefulWidget {
  const DayStack({
    super.key,
    required this.days,
    required this.today,
    required this.open,
    required this.onOpen,
    required this.scenes,
    this.keyOf,
    this.entryFocus,
    this.onNavigateLeft,
    this.onBack,
  });

  final List<WeekDay> days;
  final DateTime today;
  final DateTime open;
  final ValueChanged<DateTime> onOpen;
  final AnimeScenes scenes;

  /// Lets the page scroll to a day.
  final Key? Function(DateTime day)? keyOf;
  final FocusNode? entryFocus;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onBack;

  @override
  State<DayStack> createState() => _DayStackState();
}

class _DayStackState extends State<DayStack> {
  static const _closed = 92.0;
  static const _titleSize = 25.0;

  final Map<DateTime, String> _picked = {};

  int _pickOf(WeekDay day) {
    final key = _picked[day.day];
    final index = key == null ? -1 : day.airings.indexWhere((view) => view.airing.key == key);
    return index >= 0 ? index : firstPick(day.airings);
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final isNow = widget.days.any((day) => day.day == widget.today);
    bool gone(WeekDay day) => isNow && day.day.isBefore(widget.today);
    final before = [
      for (final day in widget.days)
        if (gone(day) && day.airings.isNotEmpty) day,
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return Column(
          crossAxisAlignment: .stretch,
          children: [
            for (final day in widget.days)
              if (!gone(day))
                if (day.airings.isNotEmpty) _day(context, day, width) else if (day.day == widget.today) _quiet(context),
            if (before.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.only(top: 18, bottom: 12),
                child: Text(
                  t.calendar.earlierThisWeek,
                  style: TextStyle(color: tk.text, fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
              for (final day in before) _day(context, day, width),
            ],
          ],
        );
      },
    );
  }

  Widget _quiet(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 2, 2, 16),
    child: Text(t.calendar.quietToday, style: TextStyle(color: tokens(context).textMuted, fontSize: 14.5)),
  );

  Widget _day(BuildContext context, WeekDay day, double width) {
    final tk = tokens(context);
    final isOpen = day.day == widget.open;
    final isToday = day.day == widget.today;
    final picked = _pickOf(day);
    final view = day.airings[picked];
    final schedule = DaySchedule.heightFor(context, day.airings.length, _titleSize);
    final picture = math.min(width * 9 / 16, 340.0);
    // The words begin over the lower part of the picture.
    final open = math.max(picture + schedule - 76, picture);
    final closed = MediaQuery.textScalerOf(context).scale(_closed);
    final change = MonoMotion.shape(context);
    void tap() => isOpen ? view.onOpen() : widget.onOpen(day.day);
    return Padding(
      key: widget.keyOf?.call(day.day),
      padding: const EdgeInsets.only(bottom: 10),
      child: FocusableWrapper(
        focusNode: isOpen ? widget.entryFocus : null,
        semanticLabel: [longDay(day.day), for (final view in day.airings) view.airing.anime.title].join(', '),
        excludeChildSemantics: !isOpen,
        borderRadius: tk.radiusMd,
        disableScale: true,
        onSelect: tap,
        onNavigateLeft: widget.onNavigateLeft,
        onBack: widget.onBack,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: tap,
          child: AnimatedContainer(
            duration: change,
            curve: MonoMotion.emphasized,
            height: isOpen ? open : closed,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(tk.radiusMd),
              color: tk.text.withValues(alpha: 0.05),
            ),
            child: Stack(
              children: [
                // It only slides into place: its size stays the same.
                AnimatedPositioned(
                  duration: change,
                  curve: MonoMotion.emphasized,
                  left: isOpen ? 0 : width * 0.34,
                  top: isOpen ? 0 : (closed - picture) * 0.3,
                  width: width,
                  height: picture,
                  child: AnimatedOpacity(
                    duration: change,
                    opacity: isOpen
                        ? 1
                        : view.isOut
                        ? 0.45
                        : 0.8,
                    child: _Picture(view: view, scenes: widget.scenes, open: isOpen),
                  ),
                ),
                // The name of the day stands on the picture.
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 64,
                  child: AnimatedOpacity(
                    duration: change,
                    opacity: isOpen ? 1 : 0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [tk.bg.withValues(alpha: 0.72), tk.bg.withValues(alpha: 0)],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 14,
                  right: 14,
                  top: 0,
                  height: closed,
                  child: AnimatedOpacity(
                    duration: MonoMotion.fill(context),
                    opacity: isOpen ? 0 : 1,
                    child: _brief(context, day, view, isToday: isToday),
                  ),
                ),
                Positioned(
                  left: 14,
                  top: 12,
                  child: AnimatedOpacity(
                    duration: MonoMotion.fill(context),
                    opacity: isOpen ? 1 : 0,
                    child: _name(context, day.day, isToday: isToday),
                  ),
                ),
                if (isOpen)
                  Positioned(
                    left: -2,
                    right: 0,
                    top: open - schedule,
                    height: schedule,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: change,
                      curve: Curves.easeOut,
                      builder: (context, shown, child) => Opacity(opacity: shown, child: child),
                      child: DaySchedule(
                        airings: day.airings,
                        picked: picked,
                        onPick: (index) => setState(() => _picked[day.day] = day.airings[index].airing.key),
                        titleSize: _titleSize,
                        note: day.note,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _name(BuildContext context, DateTime day, {required bool isToday}) {
    final tk = tokens(context);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: isToday ? t.calendar.today : capital(shortWeekday(day))),
          TextSpan(
            text: '  ${day.day}',
            style: TextStyle(color: tk.text.withValues(alpha: 0.66)),
          ),
        ],
      ),
      maxLines: 1,
      style: TextStyle(color: tk.text, fontSize: 15, fontWeight: FontWeight.w800),
    );
  }

  Widget _brief(BuildContext context, WeekDay day, AiringView view, {required bool isToday}) {
    final tk = tokens(context);
    final airing = view.airing;
    final soft = TextStyle(
      color: tk.text.withValues(alpha: 0.72),
      fontSize: 13,
      height: 1.4,
      fontWeight: FontWeight.w600,
    );
    return FractionallySizedBox(
      widthFactor: 0.66,
      alignment: Alignment.centerLeft,
      child: Column(
        crossAxisAlignment: .start,
        mainAxisAlignment: .center,
        children: [
          _name(context, day.day, isToday: isToday),
          const SizedBox(height: 4),
          Text(
            airing.anime.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: tk.text, fontSize: 14.5, height: 1.3, fontWeight: FontWeight.w600),
          ),
          Text(
            [
              airing.hasHour ? view.clock.hour(context, airing.at) : episodesInShort(airing),
              if (day.note case final note?)
                note
              else if (day.airings.length > 1)
                t.calendar.more(n: day.airings.length - 1),
            ].join('   '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: soft,
          ),
        ],
      ),
    );
  }
}

class _Picture extends StatelessWidget {
  const _Picture({required this.view, required this.scenes, required this.open});

  final AiringView view;
  final AnimeScenes scenes;
  final bool open;

  @override
  Widget build(BuildContext context) {
    final anime = view.airing.anime;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final wide = scenes.of(anime);
        return TweenAnimationBuilder<double>(
          tween: Tween(end: open ? 1 : 0),
          duration: MonoMotion.shape(context),
          builder: (context, open, child) => ShaderMask(
            blendMode: BlendMode.dstIn,
            // Open it melts into the words below it, closed into those beside it.
            shaderCallback: (bounds) => LinearGradient(
              begin: Alignment.lerp(Alignment.centerLeft, Alignment.topCenter, open)!,
              end: Alignment.lerp(Alignment.centerRight, Alignment.bottomCenter, open)!,
              colors: [
                Colors.black.withValues(alpha: open),
                Colors.black,
                Colors.black.withValues(alpha: 1 - open),
              ],
              stops: const [0, 0.5, 1],
            ).createShader(bounds),
            child: child,
          ),
          child: AnimatedSwitcher(
            duration: MonoMotion.shape(context),
            layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
            child: wide != null
                ? SceneImage(
                    key: ValueKey(anime.id),
                    scene: wide,
                    width: size.width,
                    height: size.height,
                    onLost: () => scenes.lost(anime),
                  )
                : OptimizedMediaImage(
                    key: ValueKey(-anime.id),
                    imagePath: anime.banner ?? anime.cover,
                    width: size.width,
                    height: size.height,
                    imageType: ImageType.art,
                    alignment: anime.banner == null ? const Alignment(0, -0.5) : Alignment.center,
                    placeholder: (_, _) => const SizedBox.expand(),
                    errorWidget: (_, _, _) => const SizedBox.expand(),
                  ),
          ),
        );
      },
    );
  }
}
