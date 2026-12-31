import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../people/people.dart';
import '../../theme/mono_tokens.dart';
import '../../widgets/app_icon.dart';
import 'page/reveal.dart';

/// Says that the server is this person's: a crown, in a gold nothing else in
/// the app has.
class OwnerTag extends StatelessWidget {
  const OwnerTag({super.key, this.large = false});

  /// For a page of their own, where light runs over it once.
  final bool large;

  @override
  Widget build(BuildContext context) {
    final dark = tokens(context).bg.computeLuminance() < 0.4;
    final gold = dark ? const Color(0xFFF3C767) : const Color(0xFF8A5B00);
    final tag = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(99),
        color: gold.withValues(alpha: 0.13),
        border: Border.all(color: gold.withValues(alpha: 0.42)),
      ),
      child: Padding(
        padding: large ? const EdgeInsets.fromLTRB(11, 5, 14, 5) : const EdgeInsets.fromLTRB(6, 1.5, 8, 1.5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(Symbols.crown_rounded, fill: 1, size: large ? 20 : 13, color: gold),
            SizedBox(width: large ? 6 : 3.5),
            Text(
              t.people.owner,
              maxLines: 1,
              style: TextStyle(
                color: gold,
                fontSize: large ? 15.5 : 11.5,
                height: 1.3,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
              ),
            ),
          ],
        ),
      ),
    );
    return large && canMove(context) ? _Sheen(child: tag) : tag;
  }
}

/// Light that runs over [child] once, and again when the mouse comes.
class _Sheen extends StatefulWidget {
  const _Sheen({required this.child});

  final Widget child;

  @override
  State<_Sheen> createState() => _SheenState();
}

class _SheenState extends State<_Sheen> with SingleTickerProviderStateMixin {
  late final AnimationController _run = AnimationController(vsync: this, duration: const Duration(milliseconds: 2100))
    ..forward();

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) {
      // Without the wait there is before the first time.
      if (!_run.isAnimating) _run.forward(from: 0.5);
    },
    child: CustomPaint(foregroundPainter: _SheenPainter(_run), child: widget.child),
  );
}

class _SheenPainter extends CustomPainter {
  _SheenPainter(this.run) : super(repaint: run);

  final Animation<double> run;

  @override
  void paint(Canvas canvas, Size size) {
    final at = part(run.value, 0.5, 1, Curves.easeInOut);
    if (at <= 0 || at >= 1) return;
    final band = Rect.fromCenter(
      center: Offset(size.width * (at * 1.8 - 0.4), size.height / 2),
      width: size.height * 1.7,
      height: size.height,
    );
    canvas
      ..clipRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.height / 2)))
      ..drawRect(
        band,
        Paint()
          ..shader = LinearGradient(
            colors: [
              Colors.white.withValues(alpha: 0),
              Colors.white.withValues(alpha: 0.55),
              Colors.white.withValues(alpha: 0),
            ],
            transform: const GradientRotation(0.35),
          ).createShader(band),
      );
  }

  @override
  bool shouldRepaint(_SheenPainter old) => old.run != run;
}

/// Someone's name on one line, with the owner's tag and what else is to be
/// said [beside] it.
class PersonName extends StatelessWidget {
  const PersonName(this.person, {super.key, required this.style, this.beside});

  final Person person;
  final TextStyle style;
  final String? beside;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        TextSpan(text: person.name),
        if (person.isOwner)
          const WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(padding: EdgeInsets.only(left: 8), child: OwnerTag()),
          ),
        if (beside case final beside?)
          TextSpan(
            text: '  $beside',
            style: TextStyle(color: tokens(context).textMuted, fontSize: 12.5, fontWeight: FontWeight.w500),
          ),
      ],
    ),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: style,
  );
}
