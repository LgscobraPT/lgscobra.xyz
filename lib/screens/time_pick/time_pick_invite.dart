import 'dart:async';

import 'package:flutter/material.dart';

import '../../i18n/strings.g.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/formatters.dart';
import '../../utils/platform_detector.dart';
import 'evening_line.dart';
import 'time_pick_screen.dart';

/// Asks on the home page how much time there is; every answer opens the page
/// that finds something to watch in it.
class TimePickInvite extends StatefulWidget {
  const TimePickInvite({super.key, this.now});

  final DateTime Function()? now;

  static const choices = [
    Duration(minutes: 30),
    Duration(hours: 1),
    Duration(minutes: 90),
    Duration(hours: 2),
    Duration(minutes: 150),
    Duration(hours: 3),
  ];

  @override
  State<TimePickInvite> createState() => _TimePickInviteState();
}

class _TimePickInviteState extends State<TimePickInvite> {
  static const _gap = 10.0;
  static const _narrowest = 124.0;

  late DateTime _now = _clock();
  Timer? _minute;

  DateTime _clock() => widget.now?.call() ?? DateTime.now();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The hours on the answers move only while someone can see them.
    if (TickerMode.valuesOf(context).enabled) {
      _now = _clock();
      _minute ??= _tick();
    } else {
      _minute?.cancel();
      _minute = null;
    }
  }

  Timer _tick() => Timer(Duration(seconds: 60 - _clock().second), () {
    if (!mounted) return;
    setState(() {
      _now = _clock();
      _minute = _tick();
    });
  });

  @override
  void dispose() {
    _minute?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final desktop = PlatformDetector.usesTopNavigation(context);
    final edge = desktop ? PlatformDetector.desktopPageGutter : 16.0;
    final is24Hour = MediaQuery.alwaysUse24HourFormatOf(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(0, desktop ? 2 : 10, 0, desktop ? 34 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(edge, 2, edge, 12),
            child: Text(
              t.timePick.homeTitle,
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontSize: 21, fontWeight: FontWeight.w700, letterSpacing: -0.4),
            ),
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              final count = TimePickInvite.choices.length;
              final room = (constraints.maxWidth - 2 * edge - (count - 1) * _gap) / count;
              final width = room < _narrowest ? _narrowest : room;
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: edge),
                child: Row(
                  children: [
                    for (final (i, time) in TimePickInvite.choices.indexed)
                      Padding(
                        padding: EdgeInsets.only(left: i == 0 ? 0 : _gap),
                        child: SizedBox(
                          width: width,
                          child: _TimeTile(
                            time: time,
                            until: t.timePick.until(time: formatClockTime(_now.add(time), is24Hour: is24Hour)),
                            onTap: () => unawaited(openTimePick(context, available: time)),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _TimeTile extends StatefulWidget {
  const _TimeTile({required this.time, required this.until, required this.onTap});

  final Duration time;
  final String until;
  final VoidCallback onTap;

  @override
  State<_TimeTile> createState() => _TimeTileState();
}

class _TimeTileState extends State<_TimeTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Semantics(
      button: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: tk.normal,
            padding: const EdgeInsets.fromLTRB(16, 13, 16, 14),
            decoration: BoxDecoration(
              color: tk.text.withValues(alpha: _hovered ? 0.11 : 0.055),
              borderRadius: BorderRadius.circular(tk.radiusMd),
              border: Border.all(color: tk.text.withValues(alpha: _hovered ? 0.22 : 0.07)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  formatDurationTextual(widget.time.inMilliseconds),
                  maxLines: 1,
                  style: TextStyle(color: tk.text, fontSize: 16, height: 1.25, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  widget.until,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: tk.textMuted, fontSize: 13, height: 1.3),
                ),
                const SizedBox(height: 11),
                _buildShare(tk),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// How much of the evening it takes, like the line on the page it opens.
  Widget _buildShare(MonoTokens tk) => ClipRRect(
    borderRadius: BorderRadius.circular(1.5),
    child: SizedBox(
      height: 3,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: tk.text.withValues(alpha: 0.12)),
          FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: widget.time.inMinutes / kMostTime.inMinutes,
            child: DecoratedBox(decoration: BoxDecoration(gradient: tk.auroraLine)),
          ),
        ],
      ),
    ),
  );
}
