import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../people/people.dart';
import '../../../people/people_board.dart';
import '../../../theme/mono_tokens.dart';
import '../../../utils/formatters.dart';
import '../person_status.dart';
import 'person_light.dart';
import 'reveal.dart';

/// What someone is watching at this moment, with the time running along.
class PersonNow extends StatefulWidget {
  const PersonNow({super.key, required this.person, required this.board, required this.tone});

  final Person person;
  final PeopleBoard board;
  final LightTone tone;

  @override
  State<PersonNow> createState() => _PersonNowState();
}

class _PersonNowState extends State<PersonNow> {
  Timer? _clock;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _clock?.cancel();
    _clock = TickerMode.valuesOf(context).enabled
        ? Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}))
        : null;
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.person.now;
    if (now == null) return const SizedBox.shrink();
    final tk = tokens(context);
    final title = widget.board.titleOf(now.itemId);
    final what = title == null ? t.people.watchingSomething : titleInShort(title);
    final position = now.positionAfter(DateTime.now().difference(widget.board.askedAt));
    final known = now.runtime > Duration.zero;
    final digits = TextStyle(
      color: tk.text.withValues(alpha: 0.72),
      fontSize: 13.5,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 430),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              SoundBars(color: widget.tone.mark, moving: !now.isPaused),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  now.isMusic ? t.people.listening(title: what) : what,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: tk.text, fontSize: 17, height: 1.3, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          if (known) ...[
            const SizedBox(height: 11),
            _Line(value: position.inMilliseconds / now.runtime.inMilliseconds, tone: widget.tone, muted: now.isPaused),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                children: [
                  Text('${formatDurationTimestamp(position)} / ${formatDurationTimestamp(now.runtime)}', style: digits),
                  Text(
                    now.isPaused
                        ? t.people.paused
                        : t.videoControls.endsAt(
                            time: formatClockTime(
                              DateTime.now().add(now.runtime - position),
                              is24Hour: MediaQuery.alwaysUse24HourFormatOf(context),
                            ),
                          ),
                    style: digits,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.value, required this.tone, required this.muted});

  final double value;
  final LightTone tone;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Container(
      height: 5,
      width: double.infinity,
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(color: tk.text.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(3)),
      child: FractionallySizedBox(
        widthFactor: value.clamp(0.0, 1.0),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: muted ? null : tone.line,
            color: muted ? tk.text.withValues(alpha: 0.55) : null,
            borderRadius: BorderRadius.circular(3),
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

/// Three bars that go up and down while something plays. They rest while they
/// are scrolled away, which is found out whenever this is built again.
class SoundBars extends StatefulWidget {
  const SoundBars({super.key, required this.color, this.moving = true, this.size = 16});

  final Color color;
  final bool moving;
  final double size;

  @override
  State<SoundBars> createState() => _SoundBarsState();
}

class _SoundBarsState extends State<SoundBars> {
  static const _round = Duration(milliseconds: 1400);

  /// Enough for something this small: every step draws the page again.
  static const _step = Duration(milliseconds: 42);

  final ValueNotifier<double> _beat = ValueNotifier(0);
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _run();
  }

  @override
  void didUpdateWidget(SoundBars old) {
    super.didUpdateWidget(old);
    _run(inView: isInView(context));
  }

  void _run({bool inView = true}) {
    if (widget.moving && inView && canMove(context) && TickerMode.valuesOf(context).enabled) {
      _timer ??= Timer.periodic(
        _step,
        (_) => _beat.value = (_beat.value + _step.inMilliseconds / _round.inMilliseconds) % 1,
      );
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(size: Size.square(widget.size), painter: _BarsPainter(_beat, widget.color)),
  );
}

class _BarsPainter extends CustomPainter {
  const _BarsPainter(this.beat, this.color) : super(repaint: beat);

  final ValueListenable<double> beat;
  final Color color;

  /// How often each goes up and down in a round, and where it starts.
  static const _bars = [(2, 0.15), (3, 0.55), (2, 0.8)];

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width / (_bars.length * 1.7 - 0.7);
    for (final (i, (times, from)) in _bars.indexed) {
      final phase = (beat.value * times + from) % 1;
      final height = size.height * (0.3 + 0.7 * (1 - (2 * phase - 1).abs()));
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * width * 1.7, size.height - height, width, height),
          Radius.circular(width / 2),
        ),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) => old.color != color || old.beat != beat;
}
