import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../focus/input_mode_tracker.dart';
import '../i18n/strings.g.dart';
import '../theme/mono_tokens.dart';
import '../widgets/app_icon.dart';
import '../widgets/growing_card.dart';
import 'track_taste.dart';

/// Titles of a kind start differently from now on.
class HabitNews {
  const HabitNews(this.kind, this.words, {required this.onlyHere});

  final TitleKind kind;

  /// How they start.
  final String words;

  /// Takes it back: it was meant for this title alone.
  final VoidCallback onlyHere;
}

/// Says over the film what was just learned, for a moment, with a way to keep
/// it to this title.
class HabitNotice extends StatefulWidget {
  const HabitNotice({super.key, required this.news});

  final ValueNotifier<HabitNews?> news;

  @override
  State<HabitNotice> createState() => _HabitNoticeState();
}

class _HabitNoticeState extends State<HabitNotice> with SingleTickerProviderStateMixin {
  static const _stays = Duration(seconds: 7);
  static const _again = Duration(seconds: 2);

  late final _shown = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    reverseDuration: const Duration(milliseconds: 220),
  );
  HabitNews? _news;
  Timer? _timer;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    widget.news.addListener(_look);
  }

  @override
  void didUpdateWidget(HabitNotice old) {
    super.didUpdateWidget(old);
    if (old.news == widget.news) return;
    old.news.removeListener(_look);
    widget.news.addListener(_look);
  }

  @override
  void dispose() {
    widget.news.removeListener(_look);
    _timer?.cancel();
    _shown.dispose();
    super.dispose();
  }

  void _look() {
    final news = widget.news.value;
    if (news == null) {
      if (_news != null) unawaited(_leave());
      return;
    }
    setState(() => _news = news);
    if (MediaQuery.disableAnimationsOf(context)) {
      _shown.value = 1;
    } else {
      unawaited(_shown.forward(from: 0));
    }
    _timer?.cancel();
    _timer = Timer(_stays, _leaveUnlessHovered);
  }

  void _leaveUnlessHovered() {
    if (_hovered) {
      _timer = Timer(_again, _leaveUnlessHovered);
    } else {
      unawaited(_leave());
    }
  }

  Future<void> _leave() async {
    _timer?.cancel();
    final leaving = _news;
    await _shown.reverse().orCancel.catchError((Object _) {});
    if (!mounted || _news != leaving) return;
    if (widget.news.value == leaving) widget.news.value = null;
    setState(() => _news = null);
  }

  @override
  Widget build(BuildContext context) {
    final news = _news;
    if (news == null) return const SizedBox.shrink();
    final tk = tokens(context);
    final width = math.min(MediaQuery.sizeOf(context).width - 24, 560.0);
    final drop = CurvedAnimation(parent: _shown, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    // A remote has nothing to press it with: the card of the sound and the
    // subtitles has the same switch.
    final canPress = !InputModeTracker.isKeyboardMode(context);
    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.only(top: 72),
          child: AnimatedBuilder(
            animation: drop,
            builder: (context, child) => Transform.translate(
              offset: Offset(0, (drop.value - 1) * 28),
              child: Opacity(opacity: drop.value.clamp(0.0, 1.0), child: child),
            ),
            child: MouseRegion(
              onEnter: (_) => _hovered = true,
              onExit: (_) => _hovered = false,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: width),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: tk.surface.withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: tk.text.withValues(alpha: 0.12)),
                    boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 30, offset: Offset(0, 12))],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 10, 10),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppIcon(Symbols.record_voice_over_rounded, size: 22, color: tk.accent),
                        const SizedBox(width: 14),
                        Flexible(
                          child: Semantics(
                            liveRegion: true,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  t.trackHabits.fromNowOn,
                                  style: TextStyle(fontSize: 12, height: 1.25, color: tk.textMuted),
                                ),
                                Text(
                                  news.words,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    height: 1.3,
                                    fontWeight: FontWeight.w700,
                                    color: tk.text,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        if (canPress)
                          CardPressable(
                            label: t.trackHabits.onlyThis,
                            radius: 16,
                            onTap: () {
                              news.onlyHere();
                              unawaited(_leave());
                            },
                            builder: (context, lit) => AnimatedContainer(
                              duration: tk.normal,
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(16),
                                color: tk.text.withValues(alpha: lit ? 0.16 : 0.08),
                              ),
                              child: Text(
                                t.trackHabits.onlyThis,
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: tk.text),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
