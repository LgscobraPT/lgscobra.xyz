import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../focus/dpad_navigator.dart';
import '../focus/key_event_utils.dart';
import '../i18n/strings.g.dart';
import '../services/device_performance.dart';
import '../theme/aurora.dart';
import '../theme/mono_tokens.dart';
import 'badge_kind.dart';
import 'badge_pin.dart';
import 'badge_words.dart';
import 'earned_badges.dart';

/// Takes a pin in hand and says what it is for. It comes from [from], the
/// place of the smaller one on the screen, and goes back there.
///
/// [earned] is null for one that is still to get; [count] is how far it is.
Future<void> showBadge(BuildContext context, BadgeKind kind, {EarnedBadge? earned, int count = 0, Rect? from}) {
  final still = MediaQuery.disableAnimationsOf(context);
  return Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: still ? Duration.zero : const Duration(milliseconds: 620),
      reverseTransitionDuration: still ? Duration.zero : const Duration(milliseconds: 300),
      pageBuilder: (_, animation, _) =>
          _BadgeCloseUp(kind, earned: earned, count: count, from: from, arrival: animation),
    ),
  );
}

/// Where [box] is on the page [showBadge] opens.
Rect? placeOnScreen(BuildContext context, RenderObject? box) {
  if (box is! RenderBox || !box.hasSize) return null;
  // A television shows the app enlarged.
  final page = Navigator.of(context, rootNavigator: true).overlay?.context.findRenderObject();
  return MatrixUtils.transformRect(box.getTransformTo(page), Offset.zero & box.size);
}

class _BadgeCloseUp extends StatefulWidget {
  const _BadgeCloseUp(
    this.kind, {
    required this.earned,
    required this.count,
    required this.from,
    required this.arrival,
  });

  final BadgeKind kind;
  final EarnedBadge? earned;
  final int count;
  final Rect? from;
  final Animation<double> arrival;

  @override
  State<_BadgeCloseUp> createState() => _BadgeCloseUpState();
}

class _BadgeCloseUpState extends State<_BadgeCloseUp> with SingleTickerProviderStateMixin {
  static const _turn = 2 * math.pi;

  /// How the pin is turned around its upright axis, in radians.
  late final _spin = AnimationController.unbounded(vsync: this);

  /// How it leans towards the mouse, from -1 to 1 in both directions.
  final _lean = ValueNotifier(Offset.zero);
  late final CurvedAnimation _flight = CurvedAnimation(
    parent: widget.arrival,
    curve: const Cubic(0.2, 0, 0, 1),
    reverseCurve: Curves.easeInCubic,
  );
  late final CurvedAnimation _words = CurvedAnimation(
    parent: widget.arrival,
    curve: const Interval(0.45, 1, curve: Curves.easeOut),
  );

  bool get _isEarned => widget.earned != null;

  @override
  void initState() {
    super.initState();
    unawaited(HapticFeedback.lightImpact());
  }

  @override
  void dispose() {
    _flight.dispose();
    _words.dispose();
    _spin.dispose();
    _lean.dispose();
    super.dispose();
  }

  void _close() {
    if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.of(context).pop();
  }

  /// Lets it turn on by itself and come to rest with its face to the front.
  void _letGo(double speed) {
    if (!_isEarned) return;
    final target = ((_spin.value + speed * 0.35) / _turn).roundToDouble() * _turn;
    if (MediaQuery.disableAnimationsOf(context)) {
      _spin.value = target;
      return;
    }
    unawaited(
      _spin.animateWith(
        SpringSimulation(
          SpringDescription.withDampingRatio(mass: 1, stiffness: 46, ratio: 0.74),
          _spin.value,
          target,
          speed,
          snapToEnd: true,
        ),
      ),
    );
  }

  void _turnOnce(int direction) => _letGo(direction * _turn * 1.9);

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    if (SelectKeyUpSuppressor.consumeIfSuppressed(event)) return KeyEventResult.handled;
    if (BackKeyUpSuppressor.consumeIfSuppressed(event)) return KeyEventResult.handled;
    if (event.logicalKey.isBackKey) return handleBackKeyAction(event, _close);
    if (event is KeyDownEvent) {
      if (event.logicalKey.isSelectKey || event.logicalKey == LogicalKeyboardKey.space) _close();
      if (event.logicalKey == LogicalKeyboardKey.arrowLeft) _turnOnce(-1);
      if (event.logicalKey == LogicalKeyboardKey.arrowRight) _turnOnce(1);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final screen = MediaQuery.sizeOf(context);
    final size = math.min(math.min(screen.width * 0.62, screen.height * 0.4), 280.0);
    final home = Rect.fromCenter(center: Offset(screen.width / 2, screen.height * 0.38), width: size, height: size);
    final words = badgeWordsFor(widget.kind, earned: _isEarned);
    return Focus(
      autofocus: true,
      onKeyEvent: _handleKey,
      child: Semantics(
        scopesRoute: true,
        namesRoute: true,
        label: words.name,
        explicitChildNodes: true,
        child: MouseRegion(
          onHover: (event) => _lean.value = Offset(
            ((event.localPosition.dx - home.center.dx) / screen.width * 2).clamp(-1, 1),
            ((event.localPosition.dy - home.center.dy) / screen.height * 2).clamp(-1, 1),
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _close,
                  child: FadeTransition(
                    opacity: widget.arrival,
                    child: ColoredBox(color: Colors.black.withValues(alpha: 0.93)),
                  ),
                ),
              ),
              if (_isEarned && !DevicePerformance.isReduced)
                Positioned.fromRect(
                  rect: home.inflate(size * 0.6),
                  child: IgnorePointer(
                    child: FadeTransition(
                      opacity: _words.drive(Tween(begin: 0, end: 0.42)),
                      child: RepaintBoundary(
                        child: ImageFiltered(
                          imageFilter: ui.ImageFilter.blur(sigmaX: 58, sigmaY: 58, tileMode: TileMode.decal),
                          child: Center(child: BadgePin(widget.kind, size: size * 1.15)),
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned(
                left: 24,
                right: 24,
                top: home.bottom + math.min(34, screen.height * 0.04),
                child: IgnorePointer(
                  child: FadeTransition(opacity: _words, child: _buildWords(tk, words)),
                ),
              ),
              Positioned.fromRect(rect: home, child: _buildPin(home)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPin(Rect home) {
    final from = widget.from ?? Rect.fromCenter(center: home.center, width: home.width / 2, height: home.width / 2);
    return AnimatedBuilder(
      animation: Listenable.merge([_flight, _spin, _lean]),
      builder: (context, _) {
        final now = Rect.lerp(from, home, _flight.value)!;
        final arrived = _flight.value;
        // One turn on the way here, none on the way back.
        final coming = widget.arrival.status == AnimationStatus.reverse || !_isEarned ? 0.0 : (1 - arrived) * _turn;
        final lean = _isEarned ? _lean.value * arrived : Offset.zero;
        final angle = _spin.value + lean.dx * 0.5 - coming;
        final showsBack = math.cos(angle) < 0;
        // The light stands still while the pin turns under it.
        final light = (math.sin(angle) * 0.9 + lean.dy * 0.15 + 0.32).clamp(-1.0, 1.0);
        return Transform(
          transform: Matrix4.translationValues(now.left - home.left, now.top - home.top, 0)
            ..scaleByDouble(now.width / home.width, now.height / home.height, 1, 1),
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0011)
              ..rotateX(-lean.dy * 0.4)
              ..rotateY(angle),
            child: showsBack
                ? BadgePinBack(widget.kind, size: home.width)
                : BadgePin(widget.kind, size: home.width, earned: _isEarned, light: arrived < 0.2 ? null : light),
          ),
        );
      },
    ).withGestures(
      onTap: _isEarned ? () => _turnOnce(1) : _close,
      onDrag: (details) {
        if (!_isEarned) return;
        _spin
          ..stop()
          ..value += details.delta.dx / home.width * math.pi;
      },
      onDragEnd: (details) => _letGo(details.velocity.pixelsPerSecond.dx / home.width * math.pi),
    );
  }

  Widget _buildWords(MonoTokens tk, ({String name, String how}) words) {
    // The page stays black whatever the theme.
    const ink = Colors.white;
    final muted = ink.withValues(alpha: 0.62);
    final goal = widget.kind.goal;
    final earned = widget.earned;
    return Column(
      children: [
        Text(
          words.name,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 32,
            height: 1.15,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.8,
            color: ink,
          ),
        ),
        const SizedBox(height: 10),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Text(
            words.how,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16.5, height: 1.4, color: ink.withValues(alpha: 0.86)),
          ),
        ),
        const SizedBox(height: 14),
        if (earned == null && goal != null && !widget.kind.secret)
          BadgeCount(count: widget.count, goal: goal, width: 220, color: muted)
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Text(
              earned == null ? t.badges.notYet : badgeStory(earned),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, height: 1.4, fontWeight: FontWeight.w600, color: muted),
            ),
          ),
      ],
    );
  }
}

extension on Widget {
  Widget withGestures({
    required VoidCallback onTap,
    required GestureDragUpdateCallback onDrag,
    required GestureDragEndCallback onDragEnd,
  }) => MouseRegion(
    cursor: SystemMouseCursors.click,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onHorizontalDragUpdate: onDrag,
      onHorizontalDragEnd: onDragEnd,
      child: this,
    ),
  );
}

/// How far someone is with a badge that is counted.
class BadgeCount extends StatelessWidget {
  const BadgeCount({super.key, required this.count, required this.goal, required this.width, required this.color});

  final int count;
  final int goal;
  final double width;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final done = math.min(count, goal);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Narrower where the words are large.
        Flexible(
          child: SizedBox(
            width: width,
            height: 4,
            child: DecoratedBox(
              decoration: BoxDecoration(color: color.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(2)),
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: done / goal,
                child: DecoratedBox(
                  decoration: BoxDecoration(gradient: tk.auroraLine, borderRadius: BorderRadius.circular(2)),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          t.badges.count(earned: done, total: goal),
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: color),
        ),
      ],
    );
  }
}
