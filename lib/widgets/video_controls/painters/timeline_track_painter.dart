import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../../media/media_source_info.dart';
import '../../../mpv/models.dart';
import '../../../theme/aurora.dart';
import '../widgets/player_focus_disc.dart';

/// Draws the whole seek bar: the track with a gap at each chapter, what is
/// buffered, what has been played in the theme's gradient, and the knob.
class TimelineTrackPainter extends CustomPainter {
  TimelineTrackPainter({
    required this.progress,
    required this.ranges,
    required this.duration,
    required this.playedColors,
    this.chapters = const [],
    this.emphasis = 0,
    this.idleKnobRadius = 0,
    this.focused = false,
    this.mark,
  });

  /// Played part, from 0 to 1.
  final double progress;
  final List<BufferRange> ranges;
  final Duration duration;
  final List<MediaChapter> chapters;
  final List<Color> playedColors;

  /// 0 for a resting bar, 1 for one under the pointer: thicker, with a knob.
  final double emphasis;

  /// Knob radius at rest: none for a mouse, small on a touch screen.
  final double idleKnobRadius;

  /// Whether keyboard or D-pad focus is on the bar.
  final bool focused;

  /// A place to find back to, from 0 to 1.
  final double? mark;

  static const double _knobRadius = 7;
  static const double _chapterGap = 3;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final thickness = lerpDouble(4, 7, focused ? 1 : emphasis)!;
    final top = (size.height - thickness) / 2;
    final radius = Radius.circular(thickness / 2);
    final durationMs = duration.inMilliseconds.toDouble();
    final segments = _segments(size.width, durationMs);

    void fill(double left, double right, Paint paint) {
      for (final (segmentLeft, segmentRight) in segments) {
        final from = left.clamp(segmentLeft, segmentRight);
        final to = right.clamp(segmentLeft, segmentRight);
        if (to <= from) continue;
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(from, top, to, top + thickness), radius), paint);
      }
    }

    fill(0, size.width, Paint()..color = const Color(0x40FFFFFF));
    if (durationMs <= 0) return;

    final buffered = Paint()..color = const Color(0x4DFFFFFF);
    for (final range in ranges) {
      fill(
        (range.start.inMilliseconds / durationMs).clamp(0.0, 1.0) * size.width,
        (range.end.inMilliseconds / durationMs).clamp(0.0, 1.0) * size.width,
        buffered,
      );
    }

    final playedTo = progress.clamp(0.0, 1.0) * size.width;
    if (playedTo > 0) {
      fill(
        0,
        playedTo,
        Paint()..shader = LinearGradient(colors: playedColors).createShader(Rect.fromLTWH(0, top, playedTo, thickness)),
      );
    }

    if (mark case final mark?) {
      final at = Offset(mark.clamp(0.0, 1.0) * size.width, size.height / 2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: at, width: 4, height: 16), const Radius.circular(2)),
        Paint()..color = activeBlue,
      );
    }

    final knob = Offset(playedTo, size.height / 2);
    if (focused) {
      paintPlayerFocusKnob(canvas, knob);
      return;
    }
    final knobRadius = lerpDouble(idleKnobRadius, _knobRadius, emphasis)!;
    if (knobRadius > 0) canvas.drawCircle(knob, knobRadius, Paint()..color = Colors.white);
  }

  List<(double, double)> _segments(double width, double durationMs) {
    final splits = <double>[];
    if (durationMs > 0) {
      for (final chapter in chapters) {
        final fraction = (chapter.startTimeOffset ?? 0) / durationMs;
        if (fraction > 0 && fraction < 1) splits.add(fraction);
      }
    }
    final edges = <double>[0, ...splits, 1];
    return [
      for (var i = 0; i < edges.length - 1; i++)
        if ((
              edges[i] * width + (i > 0 ? _chapterGap / 2 : 0),
              edges[i + 1] * width - (i < edges.length - 2 ? _chapterGap / 2 : 0),
            )
            case (final left, final right) when right > left)
          (left, right),
    ];
  }

  @override
  bool shouldRepaint(TimelineTrackPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.emphasis != emphasis ||
      oldDelegate.idleKnobRadius != idleKnobRadius ||
      oldDelegate.focused != focused ||
      oldDelegate.mark != mark ||
      oldDelegate.duration != duration ||
      !listEquals(oldDelegate.playedColors, playedColors) ||
      !listEquals(oldDelegate.ranges, ranges) ||
      !_chapterSplitsEqual(oldDelegate.chapters, chapters);

  static bool _chapterSplitsEqual(List<MediaChapter> previous, List<MediaChapter> current) {
    if (identical(previous, current)) return true;
    if (previous.length != current.length) return false;
    for (var i = 0; i < previous.length; i++) {
      if (previous[i].startTimeOffset != current[i].startTimeOffset) return false;
    }
    return true;
  }
}
