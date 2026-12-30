import 'package:flutter/material.dart';

import '../widgets/growing_card.dart';
import 'badge_close_up.dart';
import 'badge_kind.dart';
import 'badge_pin.dart';
import 'badge_words.dart';
import 'earned_badges.dart';

/// The badges someone has, side by side, latest first. A press takes one in
/// hand ([showBadge]). Nothing where there are none.
class BadgeShelf extends StatelessWidget {
  const BadgeShelf({super.key, required this.earned, this.size = 64, this.spacing = 14, this.alignment});

  final EarnedBadges earned;
  final double size;
  final double spacing;
  final WrapAlignment? alignment;

  @override
  Widget build(BuildContext context) {
    if (earned.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: spacing,
      runSpacing: spacing,
      alignment: alignment ?? WrapAlignment.start,
      children: [for (final badge in earned.all) BadgeSpot(badge.kind, earned: badge, size: size)],
    );
  }
}

/// A pin to press, with what [builder] puts around it.
class BadgeSpot extends StatefulWidget {
  const BadgeSpot(
    this.kind, {
    super.key,
    required this.size,
    this.earned,
    this.count = 0,
    this.radius = 20,
    this.autofocus = false,
    this.builder,
  });

  final BadgeKind kind;
  final double size;

  /// Null for one that is still to get.
  final EarnedBadge? earned;

  /// How far it is, for a counted one.
  final int count;
  final double radius;
  final bool autofocus;
  final Widget Function(BuildContext context, Widget pin, bool lit)? builder;

  @override
  State<BadgeSpot> createState() => _BadgeSpotState();
}

class _BadgeSpotState extends State<BadgeSpot> {
  final _pin = GlobalKey();

  /// The pin is out of its place.
  bool _away = false;

  Future<void> _take() async {
    if (_away) return;
    setState(() => _away = true);
    await showBadge(
      context,
      widget.kind,
      earned: widget.earned,
      count: widget.count,
      from: placeOnScreen(context, _pin.currentContext?.findRenderObject()),
    );
    if (mounted) setState(() => _away = false);
  }

  @override
  Widget build(BuildContext context) {
    final earned = widget.earned != null;
    final words = badgeWordsFor(widget.kind, earned: earned);
    return CardPressable(
      label: words.name,
      value: words.how,
      radius: widget.radius,
      autofocus: widget.autofocus,
      onTap: _take,
      builder: (context, lit) {
        final pin = SizedBox.square(
          key: _pin,
          dimension: widget.size,
          child: _away && earned
              ? BadgePin(widget.kind, size: widget.size, earned: false)
              : LivelyBadgePin(widget.kind, size: widget.size, lit: lit, earned: earned),
        );
        return widget.builder?.call(context, pin, lit) ?? Tooltip(message: words.name, child: pin);
      },
    );
  }
}
