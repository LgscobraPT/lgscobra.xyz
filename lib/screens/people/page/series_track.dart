import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_server_client.dart';
import '../../../people/people.dart';
import '../../../profiles/profile_avatar.dart';
import '../../../theme/mono_tokens.dart';
import '../../../utils/formatters.dart';
import '../person_tiles.dart';
import 'person_light.dart';
import 'reveal.dart';

/// A series as a road of episodes: the one whose page it is stands where they
/// have got to, and whoever is looking stands where they have.
class SeriesTrack extends StatelessWidget {
  const SeriesTrack({
    super.key,
    required this.place,
    required this.series,
    required this.client,
    required this.person,
    required this.me,
    required this.tone,
    required this.onTap,
  });

  final SeriesPlace place;
  final MediaItem series;
  final MediaServerClient? client;
  final Person person;

  /// Null on their own page.
  final Person? me;
  final LightTone tone;
  final VoidCallback onTap;

  /// It reaches this far past the margins of the page, for the frame around
  /// it when a remote control is on it.
  static const outside = 14.0;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final at = formatSeasonEpisodeLabel(place.season, place.number);
    final count = place.isComplete
        ? t.people.allSeen(total: place.episodes)
        : t.people.episodesSeen(seen: place.seen, total: place.episodes);
    final beside = _beside();
    return LitTile(
      label: [series.displayTitle, ?at, count, ?beside].join(', '),
      onTap: onTap,
      radius: 18,
      builder: (context, lit) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: outside),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final narrow = constraints.maxWidth < 560;
            final still = narrow ? 104.0 : (constraints.maxWidth * 0.21).clamp(150.0, 208.0);
            final muted = TextStyle(color: tk.text.withValues(alpha: 0.62), fontSize: 13.5, height: 1.35);
            final head = Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text(
                    series.displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: tk.text,
                      fontSize: narrow ? 16 : 19,
                      height: 1.25,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
                if (at != null && !place.isComplete) ...[
                  const SizedBox(width: 12),
                  Text(
                    at,
                    style: TextStyle(color: tone.mark, fontSize: narrow ? 14 : 16, fontWeight: FontWeight.w700),
                  ),
                ],
              ],
            );
            final track = Reveal(
              duration: const Duration(milliseconds: 1700),
              builder: (context, shown) => _Track(place: place, person: person, me: me, tone: tone, shown: shown),
            );
            final foot = Wrap(
              spacing: 14,
              children: [
                Text(count, style: muted),
                if (beside != null) Text(beside, style: muted.copyWith(color: tk.text.withValues(alpha: 0.86))),
              ],
            );
            final picture = StillWithProgress(title: series, client: client, width: still, lit: lit, radius: 12);
            return AnimatedContainer(
              duration: tk.normal,
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: tk.text.withValues(alpha: 0.07))),
              ),
              child: narrow
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            picture,
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [head, const SizedBox(height: 4), foot],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        track,
                      ],
                    )
                  : Row(
                      children: [
                        picture,
                        const SizedBox(width: 26),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [head, const SizedBox(height: 6), track, const SizedBox(height: 4), foot],
                          ),
                        ),
                      ],
                    ),
            );
          },
        ),
      ),
    );
  }

  /// How far the two are apart.
  String? _beside() {
    final mine = place.mySeen;
    if (me == null || mine == null) return null;
    if (mine == 0) return t.people.notStarted;
    final behind = place.seen - mine;
    return behind == 0
        ? t.people.even
        : behind > 0
        ? t.people.behind(n: behind)
        : t.people.ahead(n: -behind);
  }
}

class _Track extends StatelessWidget {
  const _Track({required this.place, required this.person, required this.me, required this.tone, required this.shown});

  final SeriesPlace place;
  final Person person;
  final Person? me;
  final LightTone tone;
  final Animation<double> shown;

  static const _theirs = 34.0;
  static const _mine = 26.0;
  static const _stem = 6.0;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final seasons = place.seasons.isNotEmpty
        ? place.seasons
        // From an older add-on: how many, not which.
        : [
            SeasonMarks(number: 1, seen: [for (var i = 0; i < place.episodes; i++) i < place.seen]),
          ];
    final withMe = me != null && (place.mySeen ?? 0) > 0;
    final height = _theirs + _stem + _TrackPainter.thick + (withMe ? _TrackPainter.mineAt + 3 + _stem + _mine : 4);
    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final road = _Road(seasons, constraints.maxWidth);
          final there = road.at(_standing(seasons));
          final here = withMe ? road.at(_mineStanding(seasons)) : 0.0;
          // Going through it again, they are before the end of what they saw.
          final end = math.max(there, road.lastSeen);
          double inside(double x, double size) => (x - size / 2).clamp(0, constraints.maxWidth - size);
          return AnimatedBuilder(
            animation: shown,
            builder: (context, _) {
              final go = part(shown.value, 0.08, 0.86, Curves.easeInOutCubic);
              final goMine = part(shown.value, 0.2, 1, Curves.easeInOutCubic);
              final up = part(shown.value, 0, 0.2);
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _TrackPainter(
                        road: road,
                        top: _theirs + _stem,
                        reach: end * go,
                        reachMine: withMe ? here * goMine : null,
                        tone: tone,
                        ink: tk.text,
                      ),
                    ),
                  ),
                  Positioned(
                    left: inside(there * go, _theirs),
                    // Hops along the road.
                    top: (1 - up) * 10 - math.sin(go * math.pi * 5).abs() * 5 * (1 - go),
                    child: Opacity(opacity: up, child: _face(person, _theirs, tone.mark)),
                  ),
                  if (withMe)
                    Positioned(
                      left: inside(here * goMine, _mine),
                      bottom: 0,
                      child: Opacity(opacity: up, child: _face(me!, _mine, tk.text)),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  static Widget _face(Person person, double size, Color rim) => Container(
    width: size,
    height: size,
    padding: const EdgeInsets.all(2.5),
    decoration: BoxDecoration(shape: BoxShape.circle, color: rim),
    child: ProfileAvatar(profile: person.asProfile, size: size - 5, showLockBadge: false),
  );

  /// The episode they are at, in the order of the road.
  int _standing(List<SeasonMarks> seasons) {
    var before = 0;
    var last = 0;
    for (final season in seasons) {
      if (place.seasons.isNotEmpty && season.number == place.season && place.number != null) {
        return before + (place.number! - 1).clamp(0, math.max(0, season.seen.length - 1));
      }
      final seen = season.seen.lastIndexOf(true);
      if (seen >= 0) last = before + seen;
      before += season.seen.length;
    }
    return last;
  }

  static int _mineStanding(List<SeasonMarks> seasons) {
    var before = 0;
    var last = 0;
    for (final season in seasons) {
      final seen = season.mine?.lastIndexOf(true) ?? -1;
      if (seen >= 0) last = before + seen;
      before += season.seen.length;
    }
    return last;
  }
}

/// Where each episode is along a road of a given length.
class _Road {
  _Road(this.seasons, this.width) {
    final episodes = math.max(1, seasons.fold(0, (sum, season) => sum + season.seen.length));
    final breaks = math.min(_between * (seasons.length - 1), width * 0.2);
    _break = seasons.length > 1 ? breaks / (seasons.length - 1) : 0;
    each = (width - breaks) / episodes;
  }

  static const _between = 12.0;

  final List<SeasonMarks> seasons;
  final double width;
  late final double _break;

  /// What an episode takes of it, with the gap after it.
  late final double each;

  /// The middle of the [episode]th.
  double at(int episode) {
    var x = 0.0;
    var left = episode;
    for (final season in seasons) {
      if (left < season.seen.length) return x + (left + 0.5) * each;
      left -= season.seen.length;
      x += season.seen.length * each + _break;
    }
    return width;
  }

  /// The middle of the last episode that was seen.
  double get lastSeen {
    var last = 0.0;
    for (final episode in episodes) {
      if (episode.seen) last = episode.x + each / 2;
    }
    return last;
  }

  Iterable<({double x, bool seen, bool mine})> get episodes sync* {
    var x = 0.0;
    for (final season in seasons) {
      for (final (i, seen) in season.seen.indexed) {
        yield (x: x, seen: seen, mine: season.mine?.elementAtOrNull(i) ?? false);
        x += each;
      }
      x += _break;
    }
  }
}

class _TrackPainter extends CustomPainter {
  const _TrackPainter({
    required this.road,
    required this.top,
    required this.reach,
    required this.reachMine,
    required this.tone,
    required this.ink,
  });

  final _Road road;
  final double top;

  /// How far along the lights have come on.
  final double reach;
  final double? reachMine;
  final LightTone tone;
  final Color ink;

  static const thick = 8.0;

  /// From the road to the thin line of whoever is looking.
  static const mineAt = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    final gap = road.each > 5
        ? 2.0
        : road.each > 3
        ? 1.0
        : 0.0;
    final lit = Paint()..shader = tone.line.createShader(Offset.zero & size);
    final dark = Paint()..color = ink.withValues(alpha: 0.13);
    final own = Paint()..color = ink.withValues(alpha: 0.8);
    for (final episode in road.episodes) {
      final box = Rect.fromLTWH(episode.x, top, math.max(0.5, road.each - gap), thick);
      final passed = episode.x + road.each / 2 <= reach + 0.5;
      _bar(canvas, box, episode.seen && passed ? lit : dark);
      if (reachMine case final reachMine? when episode.mine && episode.x + road.each / 2 <= reachMine + 0.5) {
        _bar(canvas, Rect.fromLTWH(box.left, box.bottom + mineAt, box.width, 3), own);
      }
    }
  }

  static void _bar(Canvas canvas, Rect box, Paint paint) => box.width < 4
      ? canvas.drawRect(box, paint)
      : canvas.drawRRect(RRect.fromRectAndRadius(box, Radius.circular(math.min(3, box.height / 2))), paint);

  @override
  bool shouldRepaint(_TrackPainter old) =>
      old.reach != reach || old.reachMine != reachMine || old.road != road || old.tone != tone || old.ink != ink;
}
