import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../watchlist/season_gaps.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/optimized_media_image.dart';

/// Numbers of seasons in words, such as 1, 3 and 5 to 8.
String seasonList(Iterable<ShelfSeason> seasons) {
  final parts = <String>[];
  for (final (first, last) in runsOf(seasons.map((season) => season.number))) {
    if (last - first > 1) {
      parts.add(t.missingSeasons.range(a: first, b: last));
    } else {
      parts.addAll(['$first', if (last > first) '$last']);
    }
  }
  if (parts.length < 2) return parts.join();
  final last = parts.removeLast();
  return t.missingSeasons.and(a: parts.join(', '), b: last);
}

/// A season and where it stands, in words.
String seasonState(ShelfSeason season) => [
  t.common.seasonNumber(number: season.number),
  switch (season.standing) {
    SeasonStanding.onServer => t.missingSeasons.stateHere,
    SeasonStanding.partly when season.have > 0 => t.missingSeasons.statePartly(have: season.have, total: season.out),
    SeasonStanding.partly => t.requests.partlyOnServer.toLowerCase(),
    SeasonStanding.missing => t.missingSeasons.stateMissing,
    SeasonStanding.asked => t.missingSeasons.stateAsked,
    SeasonStanding.failed => t.missingSeasons.stateFailed,
    SeasonStanding.coming => t.missingSeasons.stateComing,
  },
].join(', ');

/// The seasons of a series side by side like boxes on a shelf. What is missing
/// has only the shadow of its cover there. Where they do not all fit, they
/// stand spine out and the one pointed at turns to the front.
class SeasonShelf extends StatefulWidget {
  const SeasonShelf({super.key, required this.seasons, required this.height, this.fallbackUrl, this.onPointedAt});

  final List<ShelfSeason> seasons;
  final double height;

  /// The picture of a season without one.
  final String? fallbackUrl;
  final ValueChanged<ShelfSeason?>? onPointedAt;

  @override
  State<SeasonShelf> createState() => _SeasonShelfState();
}

class _SeasonShelfState extends State<SeasonShelf> {
  static const _narrowest = 7.0;

  int? _pointed;

  void _point(int? index) {
    if (index == _pointed) return;
    setState(() => _pointed = index);
    widget.onPointedAt?.call(index == null ? null : widget.seasons[index]);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final count = widget.seasons.length;
      final gap = count > 20 ? 2.0 : 5.0;
      final room = constraints.maxWidth - gap * (count - 1);
      final cover = widget.height * 2 / 3;
      final spine = math.max(_narrowest, math.min(cover, room / count));
      final pointed = _pointed != null && _pointed! < count ? _pointed : null;
      // The others make way, so that the row stays as long as it is.
      final aside = pointed == null || count == 1 ? spine : math.min(spine, (room - cover) / (count - 1));
      return SizedBox(
        height: widget.height,
        child: MouseRegion(
          onExit: (_) => _point(null),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: spine * count > room + 1 ? null : const NeverScrollableScrollPhysics(),
            child: Row(
              children: [
                for (final (index, season) in widget.seasons.indexed)
                  Padding(
                    padding: EdgeInsets.only(right: index + 1 < count ? gap : 0),
                    child: MouseRegion(
                      onEnter: (_) => _point(index),
                      child: GestureDetector(
                        onTap: () => _point(index),
                        child: AnimatedContainer(
                          duration: tokens(context).normal,
                          curve: Curves.easeOutCubic,
                          width: index == pointed ? cover : math.max(_narrowest / 2, aside),
                          height: widget.height,
                          child: SeasonBox(season: season, height: widget.height, fallbackUrl: widget.fallbackUrl),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// One season: its cover, or the shadow of it. Lights up when it is asked for.
class SeasonBox extends StatelessWidget {
  const SeasonBox({super.key, required this.season, required this.height, this.fallbackUrl});

  final ShelfSeason season;
  final double height;
  final String? fallbackUrl;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final radius = Radius.circular(math.min(tk.radiusXs, 6));
    final cover = Size(height * 2 / 3, height);
    final url = season.listing.posterUrl ?? fallbackUrl;
    final light = switch (season.standing) {
      SeasonStanding.onServer || SeasonStanding.partly => 1.0,
      SeasonStanding.asked => 0.8,
      SeasonStanding.missing || SeasonStanding.failed => 0.0,
      SeasonStanding.coming => -0.4,
    };
    final isGap = light <= 0;
    // Stays the size of the whole cover: a box that opens only shows more.
    final picture = OverflowBox(
      minWidth: cover.width,
      maxWidth: cover.width,
      minHeight: cover.height,
      maxHeight: cover.height,
      child: url == null
          ? DecoratedBox(decoration: BoxDecoration(gradient: tk.aurora))
          : OptimizedMediaImage.poster(imagePath: url, width: cover.width, height: cover.height),
    );
    return LayoutBuilder(
      builder: (context, constraints) => ClipRRect(
        borderRadius: BorderRadius.all(radius),
        child: CustomPaint(
          foregroundPainter: _Rim(
            radius: radius,
            color: season.standing == SeasonStanding.asked
                ? tk.auroraMark
                : isGap
                ? tk.text.withValues(alpha: season.standing == SeasonStanding.coming ? 0.18 : 0.42)
                : Colors.transparent,
            dashed: isGap,
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: tk.surface),
              TweenAnimationBuilder<double>(
                tween: Tween(end: light),
                duration: const Duration(milliseconds: 900),
                curve: Curves.easeOutCubic,
                builder: (context, light, child) =>
                    light >= 1 ? child! : ColorFiltered(colorFilter: ColorFilter.matrix(_shade(light)), child: child),
                child: picture,
              ),
              if (constraints.maxWidth >= 15) ...[
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment(0, 0.1),
                      end: Alignment.bottomCenter,
                      colors: [Color(0x00000000), Color(0xC0000000)],
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 7,
                  child: Column(
                    mainAxisSize: .min,
                    children: [
                      if (season.standing == SeasonStanding.asked)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 3),
                          child: AppIcon(Symbols.schedule_rounded, size: 13, color: Colors.white),
                        ),
                      Text(
                        '${season.number}',
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.visible,
                        textAlign: TextAlign.center,
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: isGap ? 0.75 : 1),
                          fontSize: 12,
                          height: 1.1,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (season.standing == SeasonStanding.partly && season.have > 0 && season.out > 0)
                Align(
                  alignment: Alignment.bottomLeft,
                  child: ColoredBox(
                    color: Colors.white.withValues(alpha: 0.28),
                    child: SizedBox(
                      height: 3,
                      width: double.infinity,
                      child: FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: (season.have / season.out).clamp(0.0, 1.0),
                        child: DecoratedBox(decoration: BoxDecoration(gradient: tk.auroraLine)),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// From the shadow of a cover, at 0 and darker still below, to its colours.
  static List<double> _shade(double light) {
    final colour = light.clamp(0.0, 1.0);
    final bright = 0.34 + 0.66 * colour + math.min(0, light) * 0.4;
    double mix(double grey, {bool own = false}) => bright * (grey * (1 - colour) + (own ? colour : 0));
    const r = 0.2126, g = 0.7152, b = 0.0722;
    return [
      mix(r, own: true), mix(g), mix(b), 0, 0, //
      mix(r), mix(g, own: true), mix(b), 0, 0,
      mix(r), mix(g), mix(b, own: true), 0, 0,
      0, 0, 0, 1, 0,
    ];
  }
}

class _Rim extends CustomPainter {
  const _Rim({required this.radius, required this.color, required this.dashed});

  final Radius radius;
  final Color color;
  final bool dashed;

  static const _dash = 5.0;
  static const _space = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (color.a == 0) return;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = dashed ? 1.2 : 1.6
      ..color = color;
    final outline = Path()..addRRect(RRect.fromRectAndRadius((Offset.zero & size).deflate(0.8), radius));
    if (!dashed) return canvas.drawPath(outline, paint);
    final dashes = Path();
    for (final metric in outline.computeMetrics()) {
      for (var at = 0.0; at < metric.length; at += _dash + _space) {
        dashes.addPath(metric.extractPath(at, at + _dash), Offset.zero);
      }
    }
    canvas.drawPath(dashes, paint);
  }

  @override
  bool shouldRepaint(_Rim old) => old.color != color || old.dashed != dashed || old.radius != radius;
}
