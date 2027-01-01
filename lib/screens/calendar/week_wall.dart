import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../focus/focusable_wrapper.dart';
import '../../focus/input_mode_tracker.dart';
import '../../focus/dpad_navigator.dart';
import '../../i18n/strings.g.dart';
import '../../services/device_performance.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_motion.dart';
import '../../theme/mono_tokens.dart';
import 'airing_cards.dart';
import 'anime_scenes.dart';
import 'calendar_words.dart';
import 'day_picture.dart';
import 'day_schedule.dart';

/// A day and what is released on it. [note] is said instead of the number of
/// other titles, where not all of them are in [airings].
typedef WeekDay = ({DateTime day, List<AiringView> airings, String? note});

/// Which of [airings] a day shows first: the next one, or the last one where
/// all of them are out.
int firstPick(List<AiringView> airings) {
  final next = airings.indexWhere((view) => !view.isOut);
  return next >= 0 ? next : math.max(0, airings.length - 1);
}

/// A week as one picture from end to end. Every day is a part of it, and the
/// one under the mouse opens: its scene, its titles and their hours.
class WeekWall extends StatefulWidget {
  const WeekWall({
    super.key,
    required this.days,
    required this.today,
    required this.passed,
    required this.open,
    required this.onOpen,
    required this.scenes,
    required this.height,
    this.opensOnHover = true,
    this.focusNode,
    this.onNavigateLeft,
    this.onNavigateUp,
    this.onBack,
  });

  /// Under this width seven days side by side are too narrow to enjoy.
  static const minWidth = 900.0;

  final List<WeekDay> days;
  final DateTime today;

  /// How much of today is over, from 0 to 1.
  final double passed;
  final DateTime open;
  final ValueChanged<DateTime> onOpen;
  final AnimeScenes scenes;

  /// Of the pictures.
  final double height;
  final bool opensOnHover;
  final FocusNode? focusNode;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onNavigateUp;
  final VoidCallback? onBack;

  @override
  State<WeekWall> createState() => _WeekWallState();
}

class _WeekWallState extends State<WeekWall> with SingleTickerProviderStateMixin {
  /// How far a picture reaches into the next one.
  static const _melt = 38.0;

  /// A closed day, as a part of its height.
  static const _widest = 0.62;
  static const _headHeight = 46.0;
  static const _segmentGap = 6.0;

  /// A mouse that only passes by opens nothing.
  static const _stay = Duration(milliseconds: 90);

  late final _move = AnimationController(vsync: this, duration: const Duration(milliseconds: 560), value: 1);
  late int _open = _indexOf(widget.open);
  late List<bool> _full = _fullOf(widget);

  /// Where the days were when they last began to move, as parts of the width.
  List<double>? _fromWidths;
  List<double>? _fromOpen;
  double _width = 0;

  final Map<DateTime, String> _picked = {};
  Timer? _staying;
  bool _focused = false;

  static List<bool> _fullOf(WeekWall wall) => [for (final day in wall.days) day.airings.isNotEmpty];

  int _indexOf(DateTime day) => widget.days.indexWhere((one) => one.day == day && one.airings.isNotEmpty);

  @override
  void initState() {
    super.initState();
    if (_open < 0) return;
    // It unfolds from seven days that are all the same.
    _fromWidths = List.filled(widget.days.length, 1 / widget.days.length);
    _fromOpen = List.filled(widget.days.length, 0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _start();
    });
    _move.value = 0;
  }

  @override
  void didUpdateWidget(WeekWall old) {
    super.didUpdateWidget(old);
    final open = _indexOf(widget.open);
    final full = _fullOf(widget);
    if (open == _open && listEquals(full, _full)) return;
    if (_width > 0) {
      _fromWidths = [for (final width in _widthsNow(_width)) width / _width];
      _fromOpen = _openNow();
    }
    _open = open;
    _full = full;
    _start();
  }

  void _start() {
    if (MediaQuery.disableAnimationsOf(context) || DevicePerformance.isReduced) {
      _move.value = 1;
    } else {
      unawaited(_move.forward(from: 0));
    }
  }

  @override
  void dispose() {
    _staying?.cancel();
    _move.dispose();
    super.dispose();
  }

  // ---------- Where everything is ----------

  double get _progress => MonoMotion.emphasized.transform(_move.value);

  List<double> _openNow() => [
    for (var index = 0; index < widget.days.length; index++)
      lerpDouble(_fromOpen?[index] ?? 0, index == _open ? 1 : 0, _progress)!,
  ];

  List<double> _widthsNow(double width) {
    final to = _widthsAt(width);
    final from = _fromWidths;
    if (from == null) return to;
    return [for (final (index, end) in to.indexed) lerpDouble(from[index] * width, end, _progress)!];
  }

  /// The width of each day once nothing moves.
  List<double> _widthsAt(double width) {
    final count = widget.days.length;
    if (_open < 0) return List.filled(count, width / count);
    final closed = _full.where((full) => full).length - 1;
    final empty = count - 1 - closed;
    final slim = (width * 0.036).clamp(66.0, 96.0);
    final least = (width * 0.088).clamp(112.0, 250.0);
    final room = width - empty * slim;
    // Its own shape, if that leaves enough for the others.
    var open = math.min(widget.height * 16 / 9, room - closed * least);
    open = math.max(open, room - closed * widget.height * _widest);
    final rest = closed == 0 ? 0.0 : (room - open) / closed;
    return [
      for (var index = 0; index < count; index++)
        index == _open
            ? open
            : _full[index]
            ? rest
            : slim,
    ];
  }

  // ---------- What is chosen ----------

  int _pickOf(WeekDay day) {
    final key = _picked[day.day];
    final index = key == null ? -1 : day.airings.indexWhere((view) => view.airing.key == key);
    return index >= 0 ? index : firstPick(day.airings);
  }

  void _pick(WeekDay day, int index) => setState(() => _picked[day.day] = day.airings[index].airing.key);

  void _entered(int index) {
    _staying?.cancel();
    if (!widget.opensOnHover || index == _open || !_full[index]) return;
    _staying = Timer(_stay, () => widget.onOpen(widget.days[index].day));
  }

  void _tapped(int index) {
    _staying?.cancel();
    if (!_full[index]) return;
    final day = widget.days[index];
    if (index != _open) return widget.onOpen(day.day);
    day.airings[_pickOf(day)].onOpen();
  }

  bool _stepDay(int by) {
    for (var index = _open + by; index >= 0 && index < _full.length; index += by) {
      if (!_full[index]) continue;
      widget.onOpen(widget.days[index].day);
      return true;
    }
    return false;
  }

  bool _stepTitle(int by) {
    if (_open < 0) return false;
    final day = widget.days[_open];
    final index = _pickOf(day) + by;
    if (index < 0 || index >= day.airings.length) return false;
    _pick(day, index);
    return true;
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (!event.isActionable) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (!_stepDay(-1)) widget.onNavigateLeft?.call();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      _stepDay(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp && _stepTitle(-1)) return KeyEventResult.handled;
    if (key == LogicalKeyboardKey.arrowDown && _stepTitle(1)) return KeyEventResult.handled;
    return KeyEventResult.ignored;
  }

  // ---------- What is seen ----------

  @override
  Widget build(BuildContext context) {
    final head = MediaQuery.textScalerOf(context).scale(_headHeight);
    final height = widget.height;
    return FocusableWrapper(
      focusNode: widget.focusNode,
      canRequestFocus: _open >= 0,
      disableScale: true,
      delegateFocusBorder: true,
      includeFocusSemantics: false,
      onFocusChange: (focused) => setState(() => _focused = focused),
      onKeyEvent: _key,
      onSelect: _open < 0 ? null : () => _tapped(_open),
      onNavigateUp: widget.onNavigateUp,
      onBack: widget.onBack,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = _width = constraints.maxWidth;
          final ends = _widthsAt(width);
          final openWidth = _open < 0 ? width / 7 : ends[_open];
          final openSize = Size(openWidth + 2 * _melt, height);
          return SizedBox(
            width: width,
            height: head + height,
            child: AnimatedBuilder(
              animation: _move,
              builder: (context, _) {
                final widths = _widthsNow(width);
                final open = _openNow();
                final lefts = <double>[];
                var left = 0.0;
                for (final one in widths) {
                  lefts.add(left);
                  left += one;
                }
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: -_melt,
                      right: -_melt,
                      top: head,
                      height: height,
                      child: _pictures(widths, lefts, open, openSize),
                    ),
                    for (final (index, day) in widget.days.indexed)
                      Positioned(
                        key: ValueKey(day.day),
                        left: lefts[index],
                        width: widths[index],
                        top: 0,
                        bottom: 0,
                        child: _day(context, index, day, open[index], head, openWidth, ends[index]),
                      ),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }

  Widget _pictures(List<double> widths, List<double> lefts, List<double> open, Size openSize) => ExcludeSemantics(
    child: IgnorePointer(
      child: RepaintBoundary(
        // They hang from the line of the week and melt away towards their end.
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.black, Colors.black, Color(0x8C000000), Color(0x1F000000), Colors.transparent],
            stops: [0, 0.5, 0.72, 0.92, 1],
          ).createShader(bounds),
          child: Padding(
            // Between two pixels the mask would leave a thin line of them.
            padding: const EdgeInsets.symmetric(vertical: 1),
            child: Stack(
              children: [
                for (final (index, day) in widget.days.indexed)
                  if (day.airings.isNotEmpty)
                    Positioned(
                      key: ValueKey(day.day),
                      left: lefts[index],
                      width: widths[index] + 2 * _melt,
                      top: 0,
                      bottom: 0,
                      child: Builder(
                        builder: (context) {
                          final anime = day.airings[_pickOf(day)].airing.anime;
                          return DayPicture(
                            anime: anime,
                            scene: widget.scenes.of(anime),
                            onLost: () => widget.scenes.lost(anime),
                            open: open[index],
                            light: lerpDouble(day.day.isBefore(widget.today) ? 0.42 : 0.74, 1, open[index])!,
                            openSize: openSize,
                            coverWidth: widget.height * _widest + 2 * _melt,
                            melt: 2 * _melt,
                          );
                        },
                      ),
                    ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _day(
    BuildContext context,
    int index,
    WeekDay day,
    double open,
    double head,
    double openWidth,
    double closedWidth,
  ) {
    final full = day.airings.isNotEmpty;
    final isOpen = index == _open;
    final titleSize = (openWidth * 0.046).clamp(26.0, 50.0);
    final keys = _focused && InputModeTracker.isKeyboardMode(context);
    final words = !full
        ? const SizedBox.shrink()
        : Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              if (open < 1)
                Positioned(
                  left: 4,
                  bottom: 18,
                  width: math.max(0, (isOpen ? 180 : closedWidth) - 18),
                  child: Opacity(
                    opacity: (1 - open * 2.5).clamp(0, 1),
                    child: DayBrief(airings: day.airings, picked: _pickOf(day), note: day.note),
                  ),
                ),
              if (open > 0)
                Positioned(
                  left: 12,
                  bottom: 12,
                  width: math.min(openWidth - 24, (openWidth * 0.66).clamp(360.0, 760.0)),
                  child: Opacity(
                    opacity: (open * 1.8 - 0.8).clamp(0, 1),
                    child: _scrolling(
                      DaySchedule.heightFor(context, day.airings.length, titleSize),
                      DaySchedule(
                        airings: day.airings,
                        picked: _pickOf(day),
                        onPick: (index) => _pick(day, index),
                        titleSize: titleSize,
                        note: day.note,
                        lit: keys && isOpen,
                      ),
                    ),
                  ),
                ),
            ],
          );
    final body = MouseRegion(
      cursor: full ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => _entered(index),
      onExit: (_) => _staying?.cancel(),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _tapped(index),
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            SizedBox(height: head, child: _head(context, index, day, open)),
            Expanded(child: words),
          ],
        ),
      ),
    );
    if (isOpen || !full) return body;
    return Semantics(
      button: true,
      label: [longDay(day.day), for (final view in day.airings) view.airing.anime.title].join(', '),
      onTap: () => _tapped(index),
      excludeSemantics: true,
      child: body,
    );
  }

  /// More titles than the picture has room for are scrolled through.
  Widget _scrolling(double wanted, Widget child) {
    final most = widget.height - 40;
    return wanted <= most
        ? child
        : SizedBox(
            height: most,
            child: SingleChildScrollView(child: child),
          );
  }

  /// The name of the day over its part of the line.
  Widget _head(BuildContext context, int index, WeekDay day, double open) {
    final tk = tokens(context);
    final isToday = day.day == widget.today;
    final quiet = day.airings.isEmpty;
    final over = day.day.isBefore(widget.today);
    final ink = tk.text.withValues(
      alpha: lerpDouble(
        quiet
            ? 0.34
            : over
            ? 0.55
            : 0.8,
        1,
        isToday ? 1 : open,
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(right: _segmentGap),
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          Expanded(
            child: Semantics(
              header: true,
              label: [if (isToday) t.calendar.today, longDay(day.day)].join(', '),
              excludeSemantics: true,
              child: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: isToday ? t.calendar.today : capital(shortWeekday(day.day))),
                        TextSpan(
                          text: '  ${day.day.day}',
                          style: TextStyle(color: ink.withValues(alpha: ink.a * 0.62)),
                        ),
                      ],
                    ),
                    maxLines: 1,
                    style: TextStyle(color: ink, fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
          ),
          WeekLine(
            passed: isToday
                ? widget.passed
                : over
                ? 1
                : 0,
            isNow: isToday,
          ),
          const SizedBox(height: 10),
        ],
      ),
    );
  }
}

/// The part of the week's line that is over a day, lit as far as time has
/// come.
class WeekLine extends StatelessWidget {
  const WeekLine({super.key, required this.passed, required this.isNow});

  final double passed;
  final bool isNow;

  static const _height = 3.0;
  static const _knob = 11.0;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final corner = BorderRadius.circular(_height / 2);
    return SizedBox(
      height: _knob,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          return Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.centerLeft,
            children: [
              Container(
                height: _height,
                decoration: BoxDecoration(color: tk.text.withValues(alpha: 0.14), borderRadius: corner),
              ),
              if (passed > 0)
                Container(
                  width: width * passed,
                  height: _height,
                  decoration: BoxDecoration(gradient: tk.auroraLine, borderRadius: corner),
                ),
              if (isNow)
                Positioned(
                  left: (width * passed - _knob / 2).clamp(0, math.max(0, width - _knob)),
                  width: _knob,
                  height: _knob,
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: tk.text, shape: BoxShape.circle),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
