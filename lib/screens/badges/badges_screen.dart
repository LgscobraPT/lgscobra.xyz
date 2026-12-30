import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../badges/badge_case.dart';
import '../../badges/badge_close_up.dart';
import '../../badges/badge_kind.dart';
import '../../badges/badge_shelf.dart';
import '../../badges/badge_words.dart';
import '../../badges/earned_badges.dart';
import '../../focus/focusable_button.dart';
import '../../focus/key_event_utils.dart';
import '../../i18n/strings.g.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/platform_detector.dart';
import '../../widgets/app_icon.dart';

/// Opens all badges of the active profile. [context] is one inside its
/// session.
Future<void> openBadges(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const BadgesScreen()));

/// The badges the active profile has, and the places of those still to get.
class BadgesScreen extends StatefulWidget {
  const BadgesScreen({super.key});

  @override
  State<BadgesScreen> createState() => _BadgesScreenState();
}

class _BadgesScreenState extends State<BadgesScreen> with SingleTickerProviderStateMixin {
  /// The pins are put up one after the other.
  late final _arrival = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void initState() {
    super.initState();
    unawaited(context.read<BadgeCase>().sync());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_arrival.isDismissed) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _arrival.value = 1;
    } else {
      unawaited(_arrival.forward());
    }
  }

  @override
  void dispose() {
    _arrival.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final badges = context.watch<BadgeCase>();
    final earned = badges.earned;
    final missing = [
      for (final kind in BadgeKind.values)
        if (!badges.has(kind)) kind,
    ];
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final phone = size.width < 600;
    final edge = phone ? 20.0 : PlatformDetector.desktopPageGutter;
    final room = math.min(size.width, 2600.0) - 2 * edge;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) => handleBackKeyNavigation(context, event),
      child: Scaffold(
        body: AuroraBackground(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(edge, padding.top + (phone ? 12 : 20), edge, padding.bottom + 48),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: room,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildTop(context, earned, phone: phone),
                    SizedBox(height: phone ? 26 : 40),
                    if (!earned.isEmpty) _buildEarned(context, earned, room, phone: phone),
                    if (missing.isNotEmpty) ...[
                      if (!earned.isEmpty) ...[
                        SizedBox(height: phone ? 34 : 52),
                        Text(
                          t.badges.toGet,
                          style: TextStyle(
                            fontSize: phone ? 19 : 22,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                            color: tokens(context).text,
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],
                      _buildMissing(context, badges, missing, room, autofocus: earned.isEmpty),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTop(BuildContext context, EarnedBadges earned, {required bool phone}) {
    final tk = tokens(context);
    void leave() => Navigator.of(context).pop();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FocusableButton(
          useBackgroundFocus: true,
          onPressed: leave,
          child: GlassButton(
            onPressed: leave,
            size: 44,
            round: true,
            tooltip: t.common.back,
            child: const AppIcon(Symbols.arrow_back_rounded, fill: 1),
          ),
        ),
        SizedBox(height: phone ? 18 : 26),
        Text(
          earned.isEmpty ? t.badges.none : t.badges.title,
          style: TextStyle(
            fontSize: phone ? 32 : 44,
            height: 1.1,
            fontWeight: FontWeight.w800,
            letterSpacing: phone ? -0.8 : -1.2,
            color: tk.text,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          earned.isEmpty ? t.badges.noneHint : t.badges.count(earned: earned.length, total: BadgeKind.values.length),
          style: TextStyle(fontSize: 15.5, height: 1.4, fontWeight: FontWeight.w500, color: tk.textMuted),
        ),
      ],
    );
  }

  Widget _buildEarned(BuildContext context, EarnedBadges earned, double room, {required bool phone}) {
    final tk = tokens(context);
    final columns = math.max(3, room ~/ 176);
    final cell = room / columns;
    final pin = math.min(cell * 0.74, 132.0);
    return Wrap(
      runSpacing: phone ? 14 : 24,
      children: [
        for (final (index, badge) in earned.all.indexed)
          _Arriving(
            _arrival,
            order: index / math.max(12, earned.length),
            child: SizedBox(
              width: cell,
              child: BadgeSpot(
                badge.kind,
                earned: badge,
                size: pin,
                radius: 26,
                autofocus: index == 0,
                builder: (context, pin, lit) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                  child: Column(
                    children: [
                      pin,
                      const SizedBox(height: 10),
                      Text(
                        badgeWords(badge.kind).name,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: phone ? 13 : 14.5,
                          height: 1.25,
                          fontWeight: FontWeight.w600,
                          color: lit ? tk.text : tk.text.withValues(alpha: 0.86),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildMissing(
    BuildContext context,
    BadgeCase badges,
    List<BadgeKind> missing,
    double room, {
    required bool autofocus,
  }) {
    final tk = tokens(context);
    const gap = 12.0;
    final columns = math.max(1, (room + gap) ~/ (330 + gap));
    final width = (room - (columns - 1) * gap) / columns - 0.01;
    Widget card(BadgeKind kind, {required bool first}) {
      final words = badgeWordsFor(kind, earned: false);
      final goal = kind.secret ? null : kind.goal;
      final count = badges.countOf(kind);
      return BadgeSpot(
        kind,
        size: 72,
        count: count,
        radius: 24,
        autofocus: first,
        builder: (context, pin, lit) => AnimatedContainer(
          duration: tk.normal,
          padding: const EdgeInsets.fromLTRB(14, 14, 18, 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            color: tk.text.withValues(alpha: lit ? 0.075 : 0.035),
          ),
          child: Row(
            children: [
              pin,
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      words.name,
                      style: TextStyle(fontSize: 15, height: 1.25, fontWeight: FontWeight.w700, color: tk.text),
                    ),
                    const SizedBox(height: 3),
                    Text(words.how, style: TextStyle(fontSize: 13, height: 1.35, color: tk.textMuted)),
                    if (goal != null && count > 0) ...[
                      const SizedBox(height: 10),
                      BadgeCount(count: count, goal: goal, width: 110, color: tk.textMuted),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        for (var row = 0; row < missing.length; row += columns)
          Padding(
            padding: const EdgeInsets.only(bottom: gap),
            // Cards of one row are equally tall.
            child: IntrinsicHeight(
              child: Row(
                spacing: gap,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, kind) in missing.skip(row).take(columns).indexed)
                    SizedBox(
                      width: width,
                      child: card(kind, first: autofocus && row + index == 0),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Falls into its place when its turn comes.
class _Arriving extends StatelessWidget {
  const _Arriving(this.arrival, {required this.order, required this.child});

  final Animation<double> arrival;

  /// From 0 for the first to nearly 1.
  final double order;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: arrival,
      child: child,
      builder: (context, child) {
        final t = ((arrival.value - order * 0.55) / 0.45).clamp(0.0, 1.0);
        final landed = Curves.easeOutBack.transform(t);
        return Opacity(
          opacity: math.min(1, t * 2.5),
          child: Transform.scale(scale: 1.35 - 0.35 * landed, child: child),
        );
      },
    );
  }
}
