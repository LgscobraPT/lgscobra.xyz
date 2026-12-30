import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../i18n/app_locale_utils.dart';
import '../../../i18n/strings.g.dart';
import '../../../theme/mono_tokens.dart';
import '../../../utils/formatters.dart';
import 'person_light.dart';
import 'reveal.dart';

/// "3 hours", or minutes where there is less than one.
String hoursInWords(Duration time) => time < const Duration(hours: 1)
    ? formatDurationTextual(time.inMinutes * Duration.millisecondsPerMinute)
    : formatHours(time);

/// The hours of the day someone watches in, on a clock with all 24 of them,
/// midnight at the top. A hand goes round once and leaves them behind.
class PersonClock extends StatefulWidget {
  const PersonClock({super.key, required this.hours, required this.tone, this.size = 320});

  /// Midnight first.
  final List<Duration> hours;
  final LightTone tone;
  final double size;

  @override
  State<PersonClock> createState() => _PersonClockState();
}

class _PersonClockState extends State<PersonClock> {
  int? _over;

  int get _busiest {
    var best = 0;
    for (var i = 1; i < 24; i++) {
      if (widget.hours[i] > widget.hours[best]) best = i;
    }
    return best;
  }

  /// What kind of viewer that makes: by the hours around the busiest one, of
  /// which a single long film says little.
  String get _kind {
    Duration sum(List<int> hours) => hours.fold(Duration.zero, (sum, hour) => sum + widget.hours[hour]);
    final parts = [
      (sum(const [6, 7, 8, 9, 10, 11]), t.people.earlyBird),
      (sum(const [12, 13, 14, 15, 16, 17]), t.people.dayViewer),
      (sum(const [18, 19, 20, 21, 22]), t.people.eveningViewer),
      (sum(const [23, 0, 1, 2, 3, 4, 5]), t.people.nightOwl),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    return parts.first.$2;
  }

  void _point(Offset at) {
    final from = at - Offset(widget.size / 2, widget.size / 2);
    final away = from.distance / (widget.size / 2);
    final angle = (math.atan2(from.dx, -from.dy) + 2 * math.pi) % (2 * math.pi);
    final over = away < 0.4 || away > 1.05 ? null : (angle / (2 * math.pi) * 24).floor() % 24;
    if (over != _over) setState(() => _over = over);
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final locale = LocaleSettings.currentLocale.intlLocaleName;
    final is24Hour = MediaQuery.alwaysUse24HourFormatOf(context);
    String clock(int hour) => is24Hour
        ? DateFormat.Hm(locale).format(DateTime(2000, 1, 1, hour))
        : DateFormat.j(locale).format(DateTime(2000, 1, 1, hour));
    final hour = _over ?? _busiest;
    return Reveal(
      duration: const Duration(milliseconds: 1700),
      builder: (context, shown) => MouseRegion(
        onHover: (event) => _point(event.localPosition),
        onExit: (_) => setState(() => _over = null),
        child: GestureDetector(
          onTapDown: (details) => _point(details.localPosition),
          child: Semantics(
            label: '${t.people.clock}: $_kind, ${clock(_busiest)}',
            excludeSemantics: true,
            child: SizedBox.square(
              dimension: widget.size,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned.fill(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _ClockPainter(
                          hours: widget.hours,
                          shown: shown,
                          lit: _over ?? _busiest,
                          tone: widget.tone,
                          ink: tk.text,
                          labels: [
                            for (final hour in const [0, 6, 12, 18])
                              is24Hour ? hour.toString().padLeft(2, '0') : clock(hour),
                          ],
                        ),
                      ),
                    ),
                  ),
                  FadeTransition(
                    opacity: shown,
                    child: SizedBox(
                      width: widget.size * 0.34,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              clock(hour),
                              style: TextStyle(
                                color: tk.text,
                                fontSize: widget.size * 0.1,
                                height: 1.1,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.8,
                              ),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _over == null ? _kind : hoursInWords(widget.hours[hour]),
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: tk.text.withValues(alpha: 0.72), fontSize: 14, height: 1.25),
                          ),
                        ],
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
}

class _ClockPainter extends CustomPainter {
  _ClockPainter({
    required this.hours,
    required this.shown,
    required this.lit,
    required this.tone,
    required this.ink,
    required this.labels,
  }) : super(repaint: shown);

  final List<Duration> hours;
  final Animation<double> shown;
  final int lit;
  final LightTone tone;
  final Color ink;

  /// Of midnight, six, noon and eighteen.
  final List<String> labels;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final outer = size.width / 2;
    final inner = outer * 0.55;
    final most = hours.fold(1, (most, hour) => math.max(most, hour.inSeconds));
    final hand = part(shown.value, 0, 0.8, Curves.easeInOutSine) * 24;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    for (var i = 0; i < 24; i++) {
      final share = hours[i].inSeconds / most;
      final grown = part(hand, i.toDouble(), i + 3.5, Curves.easeOutBack);
      final long = (outer - inner) * 0.96;
      final width = 2 * math.pi * inner / 24 * 0.62;
      canvas
        ..save()
        ..rotate((i + 0.5) / 24 * 2 * math.pi);
      RRect bar(double length) => RRect.fromRectAndRadius(
        Rect.fromLTRB(-width / 2, -inner - length, width / 2, -inner),
        Radius.circular(width / 2),
      );
      canvas.drawRRect(bar(width), Paint()..color = ink.withValues(alpha: 0.10));
      if (share > 0) {
        canvas.drawRRect(
          bar(width + math.max(0, long - width) * share * grown),
          Paint()
            ..color = i == lit
                ? tone.mark
                : Color.lerp(tone.dim, tone.mark, share)!.withValues(alpha: 0.34 + 0.42 * share),
        );
      }
      canvas.restore();
    }
    if (shown.value < 1) {
      final fade = 1 - part(shown.value, 0.75, 1);
      canvas
        ..save()
        ..rotate(hand / 24 * 2 * math.pi)
        ..drawLine(
          Offset(0, -inner + 8),
          Offset(0, -outer),
          Paint()
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round
            ..color = ink.withValues(alpha: 0.8 * fade),
        )
        ..restore();
    }
    for (final (i, label) in labels.indexed) {
      final text = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(color: ink.withValues(alpha: 0.5), fontSize: outer * 0.075, fontWeight: FontWeight.w600),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      final angle = i / 4 * 2 * math.pi;
      final away = inner - outer * 0.085;
      // Words are wider than they are high: those at the sides come further in.
      final at = Offset(
        math.sin(angle) * (away - (i.isOdd ? text.width / 2 - outer * 0.03 : 0)),
        -math.cos(angle) * away,
      );
      text
        ..paint(canvas, at - Offset(text.width / 2, text.height / 2))
        ..dispose();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ClockPainter old) =>
      old.hours != hours || old.lit != lit || old.tone != tone || old.ink != ink || old.labels.join() != labels.join();
}
