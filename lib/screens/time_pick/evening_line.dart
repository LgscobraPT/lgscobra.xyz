import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../focus/focusable_wrapper.dart';
import '../../i18n/strings.g.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/formatters.dart';

const Duration kLeastTime = Duration(minutes: 15);
const Duration kMostTime = Duration(hours: 4);
const Duration _step = Duration(minutes: 5);

/// [time] on the scale of an [EveningLine].
Duration snapTime(Duration time) {
  final steps = (time.inSeconds / _step.inSeconds).round();
  final snapped = _step * steps;
  return snapped < kLeastTime
      ? kLeastTime
      : snapped > kMostTime
      ? kMostTime
      : snapped;
}

/// The evening from now on as a line with the hours under it. The knob stands
/// where the time is up; [filled] shows how far the title on the page gets.
class EveningLine extends StatefulWidget {
  const EveningLine({
    super.key,
    required this.now,
    required this.available,
    required this.onChanged,
    this.filled,
    this.focusNode,
    this.autofocus = false,
  });

  final DateTime now;
  final Duration available;
  final ValueChanged<Duration> onChanged;
  final Duration? filled;
  final FocusNode? focusNode;
  final bool autofocus;

  static const height = 92.0;

  @override
  State<EveningLine> createState() => _EveningLineState();
}

class _EveningLineState extends State<EveningLine> {
  static const _knob = 24.0;
  static const _trackTop = 50.0;
  static const _trackHeight = 6.0;

  bool _dragging = false;
  bool _hovered = false;

  void _set(Duration time) {
    final snapped = snapTime(time);
    if (snapped == widget.available) return;
    HapticFeedback.selectionClick();
    widget.onChanged(snapped);
  }

  void _pointAt(double x, double width) => _set(kMostTime * (x / math.max(1, width)).clamp(0.0, 1.0));

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _set(widget.available - _step);
    } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      _set(widget.available + _step);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final is24Hour = MediaQuery.alwaysUse24HourFormatOf(context);
    String clock(Duration time) => formatClockTime(widget.now.add(time), is24Hour: is24Hour);
    String spoken(Duration time) => formatDurationTextual(time.inMilliseconds, abbreviated: false);
    final move = MediaQuery.disableAnimationsOf(context) || _dragging ? Duration.zero : tk.expressive;

    return Semantics(
      slider: true,
      label: t.timePick.homeTitle,
      value: '${spoken(widget.available)}, ${t.timePick.until(time: clock(widget.available))}',
      increasedValue: spoken(snapTime(widget.available + _step)),
      decreasedValue: spoken(snapTime(widget.available - _step)),
      onIncrease: () => _set(widget.available + _step),
      onDecrease: () => _set(widget.available - _step),
      excludeSemantics: true,
      child: FocusableWrapper(
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        disableScale: true,
        useBackgroundFocus: true,
        borderRadius: tk.radiusMd,
        includeFocusSemantics: false,
        onKeyEvent: _handleKey,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            double at(Duration time) => width * (time.inSeconds / kMostTime.inSeconds).clamp(0.0, 1.0);
            final end = at(widget.available);
            final filled = widget.filled == null ? null : at(widget.filled!);
            const middle = _trackTop + _trackHeight / 2;
            Widget bar(double to, {Gradient? gradient, Color? color}) => AnimatedPositioned(
              duration: move,
              curve: Easing.emphasizedDecelerate,
              left: 0,
              top: _trackTop,
              width: to,
              height: _trackHeight,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: gradient,
                  color: color,
                  borderRadius: BorderRadius.circular(_trackHeight / 2),
                ),
              ),
            );
            return MouseRegion(
              cursor: SystemMouseCursors.click,
              onEnter: (_) => setState(() => _hovered = true),
              onExit: (_) => setState(() => _hovered = false),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                // Not on touching it: that is also how scrolling past it begins.
                onTapUp: (details) => _pointAt(details.localPosition.dx, width),
                onHorizontalDragStart: (details) {
                  setState(() => _dragging = true);
                  _pointAt(details.localPosition.dx, width);
                },
                onHorizontalDragUpdate: (details) => _pointAt(details.localPosition.dx, width),
                onHorizontalDragEnd: (_) => setState(() => _dragging = false),
                onHorizontalDragCancel: () => setState(() => _dragging = false),
                child: SizedBox(
                  height: EveningLine.height,
                  width: width,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      bar(width, color: tk.text.withValues(alpha: 0.12)),
                      bar(end, color: tk.text.withValues(alpha: 0.30)),
                      if (filled != null) bar(math.min(filled, end), gradient: tk.auroraLine),
                      Positioned(
                        left: 0,
                        right: 0,
                        top: _trackTop + _trackHeight + 14,
                        height: 18,
                        child: CustomPaint(
                          painter: _HoursPainter(
                            now: widget.now,
                            nowLabel: t.timePick.now,
                            format: (hour) => formatClockTime(hour, is24Hour: is24Hour),
                            style: DefaultTextStyle.of(context).style.copyWith(
                              fontSize: 12.5,
                              height: 1.2,
                              fontWeight: FontWeight.w600,
                              color: tk.textMuted,
                            ),
                            direction: Directionality.of(context),
                          ),
                        ),
                      ),
                      AnimatedPositioned(
                        duration: move,
                        curve: Easing.emphasizedDecelerate,
                        left: end - _knob / 2,
                        top: middle - _knob / 2,
                        width: _knob,
                        height: _knob,
                        child: AnimatedScale(
                          scale: _dragging
                              ? 1.2
                              : _hovered
                              ? 1.08
                              : 1,
                          duration: tk.fast,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: tk.text,
                              shape: BoxShape.circle,
                              border: Border.all(color: tk.bg, width: 3),
                              boxShadow: [BoxShadow(color: tk.bg.withValues(alpha: 0.5), blurRadius: 10)],
                            ),
                          ),
                        ),
                      ),
                      AnimatedPositioned(
                        duration: move,
                        curve: Easing.emphasizedDecelerate,
                        left: 0,
                        top: 4,
                        width: width,
                        height: 28,
                        child: CustomSingleChildLayout(
                          delegate: _AboveKnob(end),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: tk.aurora,
                              border: tk.auroraRim,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                              child: Text(
                                t.timePick.until(time: clock(widget.available)),
                                maxLines: 1,
                                textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                                style: TextStyle(
                                  color: tk.onAurora,
                                  fontSize: 13,
                                  height: 1.2,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Centres a label over [x] without leaving the line.
class _AboveKnob extends SingleChildLayoutDelegate {
  const _AboveKnob(this.x);

  final double x;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) =>
      Offset((x - childSize.width / 2).clamp(0, math.max(0, size.width - childSize.width)), 0);

  @override
  bool shouldRelayout(_AboveKnob oldDelegate) => oldDelegate.x != x;
}

/// Now, then the full hours, as many as have room.
class _HoursPainter extends CustomPainter {
  _HoursPainter({
    required this.now,
    required this.nowLabel,
    required this.format,
    required this.style,
    required this.direction,
  });

  final DateTime now;
  final String nowLabel;
  final String Function(DateTime hour) format;
  final TextStyle style;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    TextPainter laidOut(String text) => TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
      maxLines: 1,
    )..layout();

    final first = laidOut(nowLabel);
    first.paint(canvas, Offset.zero);
    var taken = first.width + 14;
    first.dispose();

    final tick = Paint()
      ..color = style.color!.withValues(alpha: 0.6)
      ..strokeWidth = 1.5;
    final ends = now.add(kMostTime);
    for (
      var hour = DateTime(now.year, now.month, now.day, now.hour + 1);
      !hour.isAfter(ends);
      hour = DateTime(hour.year, hour.month, hour.day, hour.hour + 1)
    ) {
      final x = size.width * hour.difference(now).inSeconds / kMostTime.inSeconds;
      canvas.drawLine(Offset(x, -10), Offset(x, -5), tick);
      final label = laidOut(format(hour));
      final left = x - label.width / 2;
      if (left >= taken && left + label.width <= size.width + 12) {
        label.paint(canvas, Offset(left, 0));
        taken = left + label.width + 14;
      }
      label.dispose();
    }
  }

  @override
  bool shouldRepaint(_HoursPainter old) =>
      old.now != now || old.nowLabel != nowLabel || old.style != style || old.direction != direction;
}
