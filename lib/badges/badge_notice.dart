import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../i18n/strings.g.dart';
import '../screens/badges/badges_screen.dart';
import '../screens/video_player_screen.dart';
import '../theme/mono_tokens.dart';
import 'badge_case.dart';
import 'badge_close_up.dart';
import 'badge_kind.dart';
import 'badge_pin.dart';
import 'badge_words.dart';

/// Tells about badges that were just earned: the pin drops in at the top of
/// the page, stays a while, and can be pressed. Waits for a film to end.
///
/// Mount it over the profile's navigator.
class BadgeNotice extends StatefulWidget {
  const BadgeNotice({super.key, required this.navigator});

  final GlobalKey<NavigatorState> navigator;

  @override
  State<BadgeNotice> createState() => _BadgeNoticeState();
}

class _BadgeNoticeState extends State<BadgeNotice> with SingleTickerProviderStateMixin {
  static const _stays = Duration(seconds: 7);
  static const _again = Duration(seconds: 3);
  static const _pinSize = 74.0;
  static const _pinsShown = 3;

  late final _shown = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 760),
    reverseDuration: const Duration(milliseconds: 260),
  );
  final _pin = GlobalKey();
  BadgeCase? _badges;
  List<BadgeKind> _news = const [];
  Timer? _timer;
  bool _hovered = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final badges = Provider.of<BadgeCase?>(context, listen: false);
    if (identical(badges, _badges)) return;
    _badges?.removeListener(_look);
    _badges = badges?..addListener(_look);
    _look();
  }

  @override
  void dispose() {
    _badges?.removeListener(_look);
    _timer?.cancel();
    _shown.dispose();
    super.dispose();
  }

  bool get _isBadTime {
    final state = WidgetsBinding.instance.lifecycleState;
    return VideoPlayerScreenState.activeGlobalKey != null ||
        (state != null && state != AppLifecycleState.resumed) ||
        // "Who's watching?" and the profile card lie over it.
        !(ModalRoute.of(context)?.isCurrent ?? true);
  }

  void _look() {
    final badges = _badges;
    // One at a time; what comes meanwhile is next.
    if (badges == null || badges.untold.isEmpty || _news.isNotEmpty) return;
    _timer?.cancel();
    // Several things can be found at once, and a film or a window in the
    // background gives no sign when it is over.
    _timer = Timer(_isBadTime ? _again : const Duration(milliseconds: 400), () {
      if (!mounted) return;
      if (_isBadTime) return _look();
      _show(badges);
    });
  }

  void _show(BadgeCase badges) {
    setState(() => _news = badges.untold);
    badges.told();
    if (MediaQuery.disableAnimationsOf(context)) {
      _shown.value = 1;
    } else {
      unawaited(_shown.forward(from: 0));
    }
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
    await _shown.reverse();
    if (!mounted) return;
    setState(() => _news = const []);
    _look();
  }

  void _open() {
    final navigator = widget.navigator.currentState;
    final badges = _badges;
    if (navigator == null || badges == null || _news.isEmpty) return;
    if (_news.length == 1) {
      final kind = _news.single;
      unawaited(
        showBadge(
          context,
          kind,
          earned: badges.earned[kind],
          from: placeOnScreen(context, _pin.currentContext?.findRenderObject()),
        ),
      );
    } else {
      unawaited(openBadges(navigator.context));
    }
    unawaited(_leave());
  }

  @override
  Widget build(BuildContext context) {
    if (_news.isEmpty) return const SizedBox.shrink();
    final tk = tokens(context);
    final single = _news.length == 1;
    final kinds = _news.take(_pinsShown).toList();
    final name = single ? badgeWords(_news.single).name : t.badges.newOnes(n: _news.length);
    final width = math.min(MediaQuery.sizeOf(context).width - 24, 420.0);
    const overlap = 0.62;
    final pinsWidth = _pinSize * (1 + (kinds.length - 1) * overlap);
    final drop = CurvedAnimation(
      parent: _shown,
      curve: const Interval(0, 0.7, curve: Curves.easeOutBack),
      reverseCurve: Curves.easeInCubic,
    );
    final pins = Stack(
      key: _pin,
      children: [
        for (final (index, kind) in kinds.indexed.toList().reversed)
          Positioned(
            left: index * _pinSize * overlap,
            child: AnimatedBuilder(
              animation: _shown,
              builder: (context, child) {
                final from = 0.28 + index * 0.1;
                final t = ((_shown.value - from) / (1 - from)).clamp(0.0, 1.0);
                final landed = _shown.status == AnimationStatus.reverse ? 1.0 : Curves.easeOutBack.transform(t);
                return Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.0014)
                    ..scaleByDouble(0.3 + 0.7 * landed, 0.3 + 0.7 * landed, 1, 1)
                    ..rotateY((1 - landed) * math.pi),
                  child: BadgePin(kind, size: _pinSize, light: t * 2.4 - 1.4),
                );
              },
            ),
          ),
      ],
    );
    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: AnimatedBuilder(
          animation: drop,
          builder: (context, child) => Transform.translate(
            offset: Offset(0, (drop.value - 1) * 130),
            child: Opacity(opacity: drop.value.clamp(0.0, 1.0), child: child),
          ),
          child: Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Semantics(
              liveRegion: true,
              button: true,
              label: '${single ? t.badges.newOne : name}: ${single ? name : t.badges.newOnesHint}',
              onTap: _open,
              excludeSemantics: true,
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                onEnter: (_) => _hovered = true,
                onExit: (_) => _hovered = false,
                child: GestureDetector(
                  onTap: _open,
                  onVerticalDragEnd: (details) {
                    if (details.velocity.pixelsPerSecond.dy < 0) unawaited(_leave());
                  },
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: width),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: tk.surface,
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(color: tk.text.withValues(alpha: 0.12)),
                        boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 34, offset: Offset(0, 14))],
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 26, 12),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(width: pinsWidth, height: _pinSize, child: pins),
                            const SizedBox(width: 16),
                            Flexible(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (single) ...[
                                    Text(
                                      t.badges.newOne,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: tk.textMuted,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                  ],
                                  Text(
                                    name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 18,
                                      height: 1.2,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.3,
                                      color: tk.text,
                                    ),
                                  ),
                                  if (!single) ...[
                                    const SizedBox(height: 3),
                                    Text(
                                      t.badges.newOnesHint,
                                      style: TextStyle(fontSize: 12.5, height: 1.3, color: tk.textMuted),
                                    ),
                                  ],
                                ],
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
        ),
      ),
    );
  }
}
