import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../i18n/strings.g.dart';
import '../../../services/device_performance.dart';
import '../../../subtitle_sync/subtitle_sync.dart';
import '../../../subtitle_sync/subtitle_sync_glimpse.dart';
import '../../../theme/mono_tokens.dart';
import '../../../utils/formatters.dart';
import 'player_card_parts.dart';

/// Lines the subtitles up with the voices in one press. While it listens, and
/// once it is done, it shows the voices of the film with the lines under them.
class SubtitleSyncTile extends StatefulWidget {
  const SubtitleSyncTile({super.key, required this.sync});

  final SubtitleSync sync;

  @override
  State<SubtitleSyncTile> createState() => _SubtitleSyncTileState();
}

class _SubtitleSyncTileState extends State<SubtitleSyncTile> {
  @override
  void initState() {
    super.initState();
    widget.sync.watchers++;
  }

  @override
  void didUpdateWidget(SubtitleSyncTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sync == widget.sync) return;
    oldWidget.sync.watchers--;
    widget.sync.watchers++;
  }

  @override
  void dispose() {
    widget.sync.watchers--;
    super.dispose();
  }

  static String _moved(Duration moved) {
    // Less than anyone notices.
    if (moved.inMilliseconds.abs() < 150) return t.subtitleVoices.right;
    final time = formatShortSeconds(moved.abs());
    return moved.isNegative ? t.subtitleVoices.earlier(time: time) : t.subtitleVoices.later(time: time);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.sync,
    builder: (context, _) {
      final sync = widget.sync, phase = sync.phase, obstacle = sync.obstacle;
      final (icon, label, value) = switch (phase) {
        _ when obstacle != null => (
          Symbols.graphic_eq_rounded,
          t.subtitleVoices.title,
          switch (obstacle) {
            SubtitleSyncObstacle.pictures => t.subtitleVoices.pictures,
            SubtitleSyncObstacle.offline => t.subtitleVoices.offline,
          },
        ),
        SubtitleSyncPhase.idle => (
          Symbols.graphic_eq_rounded,
          t.subtitleVoices.title,
          sync.isLinedUp ? t.subtitleVoices.again : t.subtitleVoices.hint,
        ),
        SubtitleSyncPhase.working => (Symbols.hearing_rounded, t.subtitleVoices.working, t.subtitleVoices.stop),
        SubtitleSyncPhase.done => (Symbols.check_rounded, t.subtitleVoices.done, _moved(sync.moved)),
        SubtitleSyncPhase.failed => (Symbols.graphic_eq_rounded, t.subtitleVoices.failed, t.subtitleVoices.failedHint),
      };
      final shown = phase == SubtitleSyncPhase.working || (phase == SubtitleSyncPhase.done && sync.glimpse != null);
      return PlayerCardTile(
        icon: icon,
        label: label,
        value: value,
        changed: phase == SubtitleSyncPhase.done || (phase == SubtitleSyncPhase.idle && sync.isLinedUp),
        onTap: obstacle != null
            ? null
            : () => switch (phase) {
                SubtitleSyncPhase.working => sync.cancel(),
                SubtitleSyncPhase.done => unawaited(sync.undo()),
                _ => unawaited(sync.start()),
              },
        below: AnimatedSize(
          duration: tokens(context).normal,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: shown
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(0, 8, 4, 2),
                  child: VoicesAndLines(
                    progress: phase == SubtitleSyncPhase.done ? 1 : sync.progress,
                    glimpse: phase == SubtitleSyncPhase.done ? sync.glimpse : null,
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
      );
    },
  );
}

/// The voices as bars, with the lines of the subtitles under them.
///
/// Without a [glimpse] both only move about, and the bars light up with the
/// [progress]. With one they are those of the film, and the lines slide from
/// where they stood to where they belong.
class VoicesAndLines extends StatefulWidget {
  const VoicesAndLines({super.key, required this.progress, this.glimpse});

  final double progress;
  final SubtitleSyncGlimpse? glimpse;

  @override
  State<VoicesAndLines> createState() => _VoicesAndLinesState();
}

class _VoicesAndLinesState extends State<VoicesAndLines> with TickerProviderStateMixin {
  late final _sway = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));
  late final _slide = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void initState() {
    super.initState();
    _move();
  }

  @override
  void didUpdateWidget(VoicesAndLines oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.glimpse != widget.glimpse) _move();
  }

  void _move() {
    if (widget.glimpse != null) {
      _sway.stop();
      if (DevicePerformance.isReduced) {
        _slide.value = 1;
      } else {
        unawaited(_slide.forward(from: 0));
      }
    } else {
      _slide.value = 0;
      if (!DevicePerformance.isReduced) unawaited(_sway.repeat());
    }
  }

  @override
  void dispose() {
    _sway.dispose();
    _slide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: widget.progress),
      duration: const Duration(milliseconds: 600),
      builder: (context, progress, _) => RepaintBoundary(
        child: CustomPaint(
          size: const Size(double.infinity, 36),
          painter: _VoicesPainter(
            sway: _sway,
            slide: _slide,
            progress: progress,
            glimpse: widget.glimpse,
            quiet: tk.text.withValues(alpha: 0.2),
            lit: tk.accent,
            line: tk.text.withValues(alpha: 0.55),
          ),
        ),
      ),
    );
  }
}

class _VoicesPainter extends CustomPainter {
  _VoicesPainter({
    required this.sway,
    required this.slide,
    required this.progress,
    required this.glimpse,
    required this.quiet,
    required this.lit,
    required this.line,
  }) : super(repaint: Listenable.merge([sway, slide]));

  final Animation<double> sway;
  final Animation<double> slide;
  final double progress;
  final SubtitleSyncGlimpse? glimpse;
  final Color quiet;
  final Color lit;
  final Color line;

  /// Stand in for the lines until the real ones are known.
  static const List<({double from, double to})> _someLines = [
    (from: 0.04, to: 0.17),
    (from: 0.21, to: 0.29),
    (from: 0.38, to: 0.56),
    (from: 0.6, to: 0.69),
    (from: 0.79, to: 0.94),
  ];

  static const double _lineHeight = 5;
  static const double _gap = 6;

  @override
  void paint(Canvas canvas, Size size) {
    final glimpse = this.glimpse;
    final arrived = glimpse == null ? 0.0 : Curves.easeInOutCubic.transform(slide.value);
    final room = size.height - _lineHeight - _gap;
    const bars = SubtitleSyncGlimpse.bars;
    final each = size.width / bars, width = math.min(each * 0.55, 4.0);
    final paint = Paint();
    bool spoken(double at) => glimpse!.lines.any((line) => at >= line.from && at <= line.to);

    for (var bar = 0; bar < bars; bar++) {
      final at = (bar + 0.5) / bars;
      final height = math.max(glimpse == null ? _anyLevel(bar) : glimpse.voices[bar], 0.12) * room;
      paint.color = switch (glimpse) {
        null => at <= progress ? lit : quiet,
        _ => Color.lerp(lit, spoken(at) ? lit : quiet, arrived)!,
      };
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(at * size.width, room / 2), width: width, height: height),
          Radius.circular(width / 2),
        ),
        paint,
      );
    }

    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    final top = size.height - _lineHeight;
    // A big step is cut short: it is the way that counts, not its length.
    final away = glimpse == null
        ? 0.05 * math.sin(2 * math.pi * sway.value)
        : -glimpse.moved.clamp(-0.45, 0.45) * (1 - arrived);
    paint.color = Color.lerp(line, lit, arrived)!;
    for (final line in glimpse?.lines ?? _someLines) {
      canvas.drawRRect(
        RRect.fromLTRBR(
          (line.from + away) * size.width + 1,
          top,
          math.max((line.to + away) * size.width - 1, (line.from + away) * size.width + _lineHeight),
          size.height,
          const Radius.circular(_lineHeight / 2),
        ),
        paint,
      );
    }
    canvas.restore();
  }

  double _anyLevel(int bar) {
    final time = 2 * math.pi * sway.value;
    return 0.5 + 0.28 * math.sin(time * 2 + bar * 0.9) * math.cos(bar * 0.37) + 0.2 * math.sin(time * 3 + bar * 2.3);
  }

  @override
  bool shouldRepaint(_VoicesPainter old) =>
      old.progress != progress || old.glimpse != glimpse || old.quiet != quiet || old.lit != lit || old.line != line;
}
