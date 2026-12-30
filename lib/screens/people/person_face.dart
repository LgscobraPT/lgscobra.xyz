import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../people/people.dart';
import '../../profiles/profile_avatar.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';

/// Someone's picture. While they watch, a ring around it shows how far they
/// are; a small mark says that they have the app open.
class PersonFace extends StatelessWidget {
  const PersonFace({
    super.key,
    required this.person,
    required this.size,
    this.progress,
    this.lit = false,
    this.line,
    this.flush = false,
  });

  final Person person;

  /// With the ring, whether or not it is drawn, so that faces line up.
  final double size;

  /// From 0 to 1; null while they watch nothing.
  final double? progress;

  /// Under the mouse or in focus.
  final bool lit;

  /// Of the ring; the colour of the app without one.
  final LinearGradient? line;

  /// Leaves no room for a ring that is not there.
  final bool flush;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final ring = math.max(2.0, size * 0.045);
    final picture = flush && progress == null ? size : size - 4 * ring;
    final mark = math.max(9.0, size * 0.2);
    return SizedBox.square(
      dimension: size,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _RingPainter(
                progress: progress,
                width: ring,
                line: line ?? tk.auroraLine,
                rest: tk.text.withValues(
                  alpha: lit
                      ? 0.7
                      : progress == null
                      ? 0
                      : 0.16,
                ),
                muted: person.now?.isPaused ?? false ? tk.text.withValues(alpha: 0.5) : null,
              ),
            ),
          ),
          Opacity(
            opacity: person.isPrivate && !person.isMe ? 0.55 : 1,
            child: ProfileAvatar(profile: person.asProfile, size: picture, showLockBadge: false),
          ),
          if (person.isOnline && progress == null)
            Positioned(
              right: ring,
              bottom: ring,
              child: Container(
                width: mark,
                height: mark,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: line?.colors.last ?? tk.auroraMark,
                  border: Border.all(color: tk.bg, width: math.max(2, mark * 0.18)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.progress,
    required this.width,
    required this.line,
    required this.rest,
    required this.muted,
  });

  final double? progress;
  final double width;
  final LinearGradient line;

  /// The way still to go.
  final Color rest;

  /// Takes the place of [line] while paused.
  final Color? muted;

  @override
  void paint(Canvas canvas, Size size) {
    final box = (Offset.zero & size).deflate(width / 2);
    final brush = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    if (rest.a > 0) canvas.drawOval(box, brush..color = rest);
    final progress = this.progress;
    if (progress == null || progress <= 0) return;
    if (muted case final muted?) {
      brush.color = muted;
    } else {
      brush
        ..color = Colors.white
        ..shader = line.createShader(box);
    }
    canvas.drawArc(box, -math.pi / 2, 2 * math.pi * progress, false, brush);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress || old.width != width || old.line != line || old.rest != rest || old.muted != muted;
}
