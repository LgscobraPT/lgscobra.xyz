import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show toBeginningOfSentenceCase;
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/focusable_wrapper.dart';
import '../../../i18n/strings.g.dart';
import '../../../mpv/mpv.dart';
import '../../../services/settings_service.dart';
import '../../../theme/aurora.dart';
import '../../../utils/formatters.dart';
import '../../app_icon.dart';
import '../widgets/finish_time_builder.dart';
import 'pause_arriving.dart';
import 'pause_evening.dart';
import 'pause_screen_controller.dart';

const Color _soft = Color(0xB8FFFFFF);
const List<Shadow> _shadow = [Shadow(color: Color(0xB3000000), blurRadius: 14)];

/// How [PauseTime] is put together.
enum PauseTimeShape {
  /// A computer's, at the end of the title's line: the words stand on the lines
  /// of the title, and the evening line above them.
  end,

  /// An upright phone's, at the left: the evening line below the words.
  stacked,

  /// A phone on its side: the evening line next to the words.
  beside,

  /// A phone without room for the evening line.
  words,
}

/// What is left, when it ends, and whether another episode fits in before the
/// hour to stop.
class PauseTime extends StatefulWidget {
  const PauseTime({
    super.key,
    required this.controller,
    required this.player,
    required this.arrival,
    required this.following,
    required this.isEpisode,
    required this.onLeave,
    this.shape = PauseTimeShape.end,
    this.now = DateTime.now,
  });

  final PauseScreenController controller;
  final Player player;
  final Animation<double> arrival;

  /// How long each of the next episodes is.
  final List<Duration> following;
  final bool isEpisode;

  /// Gives a remote or keyboard back to the player's buttons.
  final VoidCallback onLeave;

  final PauseTimeShape shape;
  final DateTime Function() now;

  /// What the moon needs beyond the end of its line. Everything else ends with
  /// the line.
  static const double beyond = 12;

  @override
  State<PauseTime> createState() => _PauseTimeState();
}

class _PauseTimeState extends State<PauseTime> {
  final FocusNode _hour = FocusNode(debugLabel: 'PauseScreenHour');

  /// The hour under the mouse, until it is let go.
  DateTime? _dragged;

  @override
  void initState() {
    super.initState();
    widget.controller.attachSpot(PauseSpot.time, _focus);
  }

  @override
  void dispose() {
    widget.controller.detachSpot(PauseSpot.time, _focus);
    _hour.dispose();
    super.dispose();
  }

  bool _focus() {
    if (_hour.context == null) return false;
    _hour.requestFocus();
    return true;
  }

  void _setHour(DateTime? hour) {
    final minutes = hour == null ? -1 : hour.hour * 60 + hour.minute;
    unawaited(SettingsService.instance.write(SettingsService.pauseStopAt, minutes));
  }

  String _clock(DateTime time) => formatClockTime(time, is24Hour: MediaQuery.alwaysUse24HourFormatOf(context));

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: SettingsService.instance.listenable(SettingsService.pauseStopAt),
      builder: (context, minutes, _) => FinishTimeBuilder(
        player: widget.player,
        now: widget.now,
        builder: (context, finish) {
          if (finish == null) return const SizedBox.shrink();
          final state = widget.player.state;
          final pace = 1 / state.rate;
          final now = widget.now();
          final left = (state.duration - state.position) * pace;
          final evening = PauseEvening(
            now: now,
            left: left,
            following: [for (final episode in widget.following) episode * pace],
            stop: _dragged ?? PauseEvening.hourNear(now, minutes),
          );
          return _buildEvening(evening, left);
        },
      ),
    );
  }

  Widget _buildEvening(PauseEvening evening, Duration left) {
    final words = _buildWords(evening, left);
    return switch (widget.shape) {
      PauseTimeShape.words => words,
      PauseTimeShape.beside => Row(
        children: [
          Flexible(child: words),
          const SizedBox(width: 28),
          Expanded(child: _buildLine(evening)),
        ],
      ),
      PauseTimeShape.end => Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildLine(evening),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(right: PauseTime.beyond),
            child: words,
          ),
        ],
      ),
      PauseTimeShape.stacked => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [words, const SizedBox(height: 10), _buildLine(evening)],
      ),
    };
  }

  bool get _atEnd => widget.shape == PauseTimeShape.end;

  void _toCast() => widget.controller.focusSpot(PauseSpot.cast);

  Widget _buildLine(PauseEvening evening) => PauseArriving(
    arrival: widget.arrival,
    from: 0.12,
    length: 0.88,
    builder: (context, drawn, _) => _EveningLine(
      evening: evening,
      shape: widget.shape,
      drawn: drawn,
      dragging: _dragged != null,
      clock: _clock,
      focusNode: _hour,
      onDragged: (hour) => setState(() => _dragged = hour),
      onDropped: () {
        _setHour(_dragged);
        setState(() => _dragged = null);
      },
      onChanged: _setHour,
      onLeft: _atEnd ? _toCast : null,
      onUp: _toCast,
      onDown: widget.onLeave,
    ),
  );

  Widget _buildWords(PauseEvening evening, Duration left) {
    final (headline, details) = _words(evening, left);
    final first = PauseRising(
      arrival: widget.arrival,
      offset: const Offset(0, 8),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        layoutBuilder: (current, previous) =>
            Stack(alignment: _atEnd ? Alignment.centerRight : Alignment.centerLeft, children: [...previous, ?current]),
        child: Text(
          headline,
          key: ValueKey(headline),
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            color: Colors.white,
            fontSize: !_atEnd
                ? 16
                : MediaQuery.widthOf(context) < 900
                ? 18
                : 21,
            height: 1.2,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
            shadows: _shadow,
          ),
        ),
      ),
    );
    final second = PauseRising(
      arrival: widget.arrival,
      from: 0.08,
      offset: const Offset(0, 8),
      child: Text(
        details,
        maxLines: 1,
        softWrap: false,
        style: TextStyle(color: _soft, fontSize: _atEnd ? 14 : 12.5, height: 1.35, shadows: _shadow),
      ),
    );
    // A click on the words is one on the film.
    return IgnorePointer(
      // Some languages need more room than others.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: _atEnd ? Alignment.topRight : Alignment.topLeft,
        child: widget.shape == PauseTimeShape.stacked
            ? Row(mainAxisSize: MainAxisSize.min, children: [first, const SizedBox(width: 10), second])
            : Column(
                crossAxisAlignment: _atEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  first,
                  if (details.isNotEmpty) ...[const SizedBox(height: 4), second],
                ],
              ),
      ),
    );
  }

  /// The headline, and what comes after it. A phone tells what is left and when
  /// it ends next to its timeline.
  (String, String) _words(PauseEvening evening, Duration left) {
    final rest = t.timePick.left(time: formatDurationTextual(left.inMilliseconds));
    final told = widget.shape == PauseTimeShape.stacked || widget.shape == PauseTimeShape.beside;
    final end = told ? null : t.videoControls.endsAt(time: _clock(evening.ends.first));
    final spare = evening.spare;
    if (spare == null) return (toBeginningOfSentenceCase(rest), end ?? '');
    final minutes = formatDurationTextual(Duration(minutes: spare.inMinutes.abs()).inMilliseconds);
    final early = spare.inMinutes >= 0;
    if (early && widget.isEpisode && evening.ends.length > 1) {
      return (
        evening.more > 0 ? t.pauseScreen.fits(n: evening.more) : t.pauseScreen.lastOne,
        toBulletedString([?end, if (!told) rest]),
      );
    }
    return (
      toBeginningOfSentenceCase(rest),
      toBulletedString([
        ?end,
        if (spare.inMinutes != 0) early ? t.pauseScreen.before(time: minutes) : t.pauseScreen.past(time: minutes),
      ]),
    );
  }
}

/// The evening from left to right: this title, the episodes after it, and the
/// hour to stop as a moon that can be moved.
class _EveningLine extends StatefulWidget {
  const _EveningLine({
    required this.evening,
    required this.shape,
    required this.drawn,
    required this.dragging,
    required this.clock,
    required this.focusNode,
    required this.onDragged,
    required this.onDropped,
    required this.onChanged,
    required this.onLeft,
    required this.onUp,
    required this.onDown,
  });

  final PauseEvening evening;
  final PauseTimeShape shape;

  /// How much of it is there already, 0 to 1.
  final double drawn;
  final bool dragging;
  final String Function(DateTime time) clock;
  final FocusNode focusNode;
  final ValueChanged<DateTime> onDragged;
  final VoidCallback onDropped;
  final ValueChanged<DateTime?> onChanged;

  /// While there is no hour: with one, left and right move that.
  final VoidCallback? onLeft;
  final VoidCallback onUp;
  final VoidCallback onDown;

  @override
  State<_EveningLine> createState() => _EveningLineState();
}

class _EveningLineState extends State<_EveningLine> {
  static const double _height = 58;
  static const double _lineTop = 28;
  static const double _thickness = 4;

  /// The invitation alone: level with the small button above the title, and
  /// below the words of an upright phone.
  static const double _lowHeight = 42;
  static const double _lowestHeight = 18;

  static const EdgeInsets _invitationSpace = EdgeInsets.fromLTRB(10, 5, 4, 5);

  /// Half the width of the moon with its hour at the left.
  static const double _moonReach = 84;
  static const Duration _step = Duration(minutes: 5);

  /// The stretch of time the line stands for, held while the moon moves so
  /// that it stays under the mouse.
  double? _held;

  double get _span {
    final evening = widget.evening;
    final last = evening.shown.last;
    final stop = evening.stop;
    final end = stop != null && stop.isAfter(last) ? stop : last;
    return math.max(60000, end.difference(evening.now).inMilliseconds.toDouble());
  }

  /// What the line shows the end of. A film alone has nothing to be compared
  /// with before there is an hour.
  List<DateTime> get _shown {
    final evening = widget.evening;
    return evening.stop == null && evening.ends.length == 1 ? const [] : evening.shown;
  }

  DateTime _snap(DateTime time) {
    final step = _step.inMinutes;
    final minute = ((time.minute + time.second / 60) / step).round() * step;
    return DateTime(time.year, time.month, time.day, time.hour, minute);
  }

  void _move(Duration by) {
    final stop = widget.evening.stop;
    if (stop != null) widget.onChanged(_snap(stop.add(by)));
  }

  @override
  Widget build(BuildContext context) {
    final evening = widget.evening;
    final target = _held ?? _span;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      height: switch (widget.shape) {
        PauseTimeShape.end when _shown.isEmpty => _lowHeight,
        PauseTimeShape.stacked when _shown.isEmpty => _lowestHeight,
        _ => _height,
      },
      child: LayoutBuilder(
        builder: (context, constraints) => TweenAnimationBuilder(
          tween: Tween(end: target),
          duration: widget.dragging ? Duration.zero : const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
          builder: (context, span, _) => _buildLine(evening, constraints.maxWidth, span),
        ),
      ),
    );
  }

  Widget _buildLine(PauseEvening evening, double width, double span) {
    final reach = width - PauseTime.beyond;
    // An hour that has gone by stands where the line begins.
    double place(DateTime time) => math.max(0, reach * time.difference(evening.now).inMilliseconds / span);
    final stop = evening.stop;
    final shown = _shown;
    // Without a line it stands with the words, and not where that would end.
    final withWords = shown.isEmpty && widget.shape != PauseTimeShape.end;
    final marks = <(int, double, String, bool)>[];
    // Where there is no room for every hour, the last one in time and the end
    // of this title are the ones to know.
    for (final index in {
      if (stop != null) math.min(evening.more, shown.length - 1),
      ...Iterable.generate(shown.length),
    }) {
      final end = shown[index];
      final hour = widget.clock(end);
      final half = hour.length * 3.5;
      if (place(end) > width) continue;
      // The first one begins with the line and the last one ends with it.
      final x = math.max(half, math.min(place(end), reach - half));
      if (marks.any((other) => (other.$2 - x).abs() < half + other.$3.length * 3.5 + 6)) continue;
      final inTime = stop == null ? index == 0 : !end.isAfter(stop.add(const Duration(minutes: 1)));
      marks.add((index, x, hour, inTime));
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (shown.isNotEmpty)
          Positioned.fill(
            key: const ValueKey('line'),
            child: IgnorePointer(
              child: CustomPaint(
                painter: _EveningPainter(
                  ends: [for (final end in shown) place(end)],
                  inTime: stop == null ? 1 : 1 + evening.more,
                  stop: stop == null ? null : place(stop),
                  limit: width * widget.drawn,
                  top: _lineTop,
                  thickness: _thickness,
                ),
              ),
            ),
          ),
        for (final (index, x, hour, bright) in marks)
          Positioned(
            key: ValueKey(index),
            left: x - 40,
            top: _lineTop + 11,
            width: 80,
            child: IgnorePointer(
              child: Opacity(
                opacity: ((width * widget.drawn - x) / 30 + 0.2).clamp(0.0, 1.0),
                child: Text(
                  hour,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.visible,
                  style: TextStyle(
                    color: bright ? const Color(0xE6FFFFFF) : const Color(0x99FFFFFF),
                    fontSize: 12,
                    height: 1.3,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    shadows: _shadow,
                  ),
                ),
              ),
            ),
          ),
        if (stop == null)
          Positioned(
            key: const ValueKey('invitation'),
            left: withWords ? -_invitationSpace.left : null,
            right: withWords ? null : PauseTime.beyond - _invitationSpace.right,
            top: withWords && widget.shape == PauseTimeShape.beside ? 16 : -7,
            child: _buildInvitation(evening),
          )
        else
          Positioned(
            // The marks come and go while it is moved past them.
            key: const ValueKey('moon'),
            left: place(stop) - _moonReach,
            top: -8,
            width: _moonReach * 2,
            height: _lineTop + 14,
            child: _buildMoon(evening),
          ),
      ],
    );
  }

  Widget _buildInvitation(PauseEvening evening) {
    return Opacity(
      opacity: ((widget.drawn - 0.6) * 2.5).clamp(0.0, 1.0),
      child: _Lit(
        focusNode: widget.focusNode,
        meaning: t.pauseScreen.hour,
        onTap: () => widget.onChanged(evening.suggestion),
        onLeft: widget.onLeft,
        onUp: widget.onUp,
        onDown: widget.onDown,
        builder: (context, lit) => Padding(
          padding: _invitationSpace,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(Symbols.bedtime_rounded, size: 15, color: lit ? Colors.white : _soft, shadows: _shadow),
              const SizedBox(width: 6),
              Text(
                t.pauseScreen.hour,
                style: TextStyle(color: lit ? Colors.white : _soft, fontSize: 12.5, height: 1.2, shadows: _shadow),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMoon(PauseEvening evening) {
    final stop = evening.stop!;
    return LayoutBuilder(
      builder: (context, _) => Transform.scale(
        scale: Curves.easeOutBack.transform(((widget.drawn - 0.55) / 0.45).clamp(0.0, 1.0)),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) => setState(() => _held = _span),
          onHorizontalDragUpdate: (details) {
            final box = this.context.findRenderObject()! as RenderBox;
            final x = box.globalToLocal(details.globalPosition).dx.clamp(0.0, box.size.width);
            final away = (_held ?? _span) * x / (box.size.width - PauseTime.beyond);
            final hour = _snap(evening.now.add(Duration(milliseconds: away.round())));
            if (hour != stop && hour.isAfter(evening.now)) widget.onDragged(hour);
          },
          onHorizontalDragEnd: (_) => _drop(),
          onHorizontalDragCancel: _drop,
          child: Tooltip(
            message: t.pauseScreen.hourHint,
            waitDuration: const Duration(milliseconds: 600),
            child: _Lit(
              focusNode: widget.focusNode,
              meaning: '${t.pauseScreen.hour}, ${widget.clock(stop)}',
              cursor: SystemMouseCursors.resizeLeftRight,
              onTap: () => widget.onChanged(null),
              onLeft: () => _move(-_step),
              onRight: () => _move(_step),
              onUp: widget.onUp,
              onDown: widget.onDown,
              builder: (context, lit) => Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: 0,
                    right: _moonReach + 13,
                    top: 9,
                    child: Text(
                      widget.clock(stop),
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        color: lit ? Colors.white : const Color(0xE6FFFFFF),
                        fontSize: 12.5,
                        height: 1.2,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        shadows: _shadow,
                      ),
                    ),
                  ),
                  Center(
                    child: Align(
                      alignment: const Alignment(0, -0.55),
                      child: AnimatedScale(
                        scale: lit || widget.dragging ? 1.18 : 1,
                        duration: const Duration(milliseconds: 160),
                        child: const AppIcon(
                          Symbols.bedtime_rounded,
                          size: 20,
                          color: Color(0xFFFFE9B8),
                          shadows: [
                            Shadow(color: Color(0x80FFE9B8), blurRadius: 12),
                            ..._shadow,
                          ],
                        ),
                      ),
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

  void _drop() {
    if (_held == null) return;
    setState(() => _held = null);
    if (widget.dragging) widget.onDropped();
  }
}

class _EveningPainter extends CustomPainter {
  const _EveningPainter({
    required this.ends,
    required this.inTime,
    required this.stop,
    required this.limit,
    required this.top,
    required this.thickness,
  });

  /// Where this title and each episode after it ends.
  final List<double> ends;

  /// How many of them, from the first, are drawn as part of the evening.
  final int inTime;

  final double? stop;

  /// Nothing is drawn beyond this yet.
  final double limit;
  final double top;
  final double thickness;

  static const double _gap = 3;

  @override
  void paint(Canvas canvas, Size size) {
    if (limit <= 0) return;
    final paint = Paint();
    var from = 0.0;
    for (final (index, end) in ends.indexed) {
      final right = math.min(end - (index == ends.length - 1 ? 0 : _gap / 2), math.min(limit, size.width));
      final left = from + (index == 0 ? 0 : _gap / 2);
      if (right > left) {
        paint
          ..shader = index == 0
              ? const LinearGradient(
                  colors: [Color(0xFF9CC3FF), activeBlue],
                ).createShader(Rect.fromLTRB(0, top, math.max(1, end), top + thickness))
              : null
          ..color = index == 0
              ? Colors.white
              : index < inTime
              ? const Color(0xB3FFFFFF)
              : const Color(0x4DFFFFFF);
        canvas.drawRRect(RRect.fromLTRBR(left, top, right, top + thickness, Radius.circular(thickness / 2)), paint);
      }
      from = end;
    }
    final stop = this.stop;
    if (stop != null && stop <= limit) {
      if (stop > ends.last + _gap) {
        canvas.drawRRect(
          RRect.fromLTRBR(ends.last + _gap, top + 1, stop, top + thickness - 1, const Radius.circular(1)),
          Paint()..color = const Color(0x40FFFFFF),
        );
      }
      canvas.drawRRect(
        RRect.fromLTRBR(stop - 1, top - 7, stop + 1, top + thickness + 4, const Radius.circular(1)),
        Paint()..color = const Color(0xFFFFE9B8),
      );
    }
    // Now.
    final centre = Offset(0, top + thickness / 2);
    final there = (limit / 40).clamp(0.0, 1.0);
    canvas
      ..drawCircle(centre, 9 * there, Paint()..color = activeBlue.withValues(alpha: 0.28 * there))
      ..drawCircle(centre, 4.5 * there, Paint()..color = Colors.white.withValues(alpha: there));
  }

  @override
  bool shouldRepaint(_EveningPainter oldDelegate) => true;
}

/// Something small that lights up under the mouse or a remote.
class _Lit extends StatefulWidget {
  const _Lit({
    required this.focusNode,
    required this.meaning,
    required this.onTap,
    required this.builder,
    required this.onUp,
    required this.onDown,
    this.onLeft,
    this.onRight,
    this.cursor = SystemMouseCursors.click,
  });

  final FocusNode focusNode;
  final String meaning;
  final VoidCallback onTap;
  final VoidCallback onUp;
  final VoidCallback onDown;
  final VoidCallback? onLeft;
  final VoidCallback? onRight;
  final MouseCursor cursor;
  final Widget Function(BuildContext context, bool lit) builder;

  @override
  State<_Lit> createState() => _LitState();
}

class _LitState extends State<_Lit> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) => FocusableWrapper(
    focusNode: widget.focusNode,
    semanticLabel: widget.meaning,
    onSelect: widget.onTap,
    onNavigateLeft: widget.onLeft ?? _stay,
    onNavigateRight: widget.onRight ?? _stay,
    onNavigateUp: widget.onUp,
    onNavigateDown: widget.onDown,
    onFocusChange: (focused) => setState(() => _focused = focused),
    delegateFocusBorder: true,
    disableScale: true,
    child: MouseRegion(
      cursor: widget.cursor,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: widget.builder(context, _hovered || _focused),
      ),
    ),
  );

  static void _stay() {}
}
