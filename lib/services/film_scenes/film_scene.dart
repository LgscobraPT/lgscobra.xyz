import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/painting.dart' show ImageProvider;

import 'scene_look.dart';

/// A moment of a film that was on screen, with its picture.
@immutable
class FilmScene {
  const FilmScene({
    required this.time,
    required this.picture,
    required this.aspect,
    required this.look,
    this.frame = const SceneFrame(),
  });

  /// Where playing goes on from to see it again.
  final Duration time;

  final ImageProvider picture;

  /// Width by height of the whole [picture], black edges included.
  final double aspect;
  final SceneLook look;
  final SceneFrame frame;
}

/// Closer than this a scene is still on screen, or as good as.
const Duration _justNow = Duration(seconds: 8);

/// How far back the first step goes, and the last one.
const Duration _nearest = Duration(seconds: 12);
const Duration _furthest = Duration(minutes: 10);

/// Below this two pictures show the same thing.
const double _alike = 0.07;

/// The scenes that lead up to [position], at most [count] of them and oldest
/// first: the last one is seconds away, and each one before it a longer step
/// further back. Pictures that repeat each other are avoided.
///
/// [scenes] are in order of time.
List<FilmScene> scenesLeadingTo(Duration position, List<FilmScene> scenes, {required int count}) {
  final before = [
    for (final scene in scenes)
      if (position - scene.time >= _justNow) scene,
  ];
  if (count <= 0 || before.isEmpty) return const [];
  if (before.length <= count) return before;

  int away(FilmScene scene) => (position - scene.time).inMilliseconds;
  final oldest = math.min(away(before.first), _furthest.inMilliseconds);
  final growth = count == 1 ? 1.0 : math.pow(math.max(1.0, oldest / _nearest.inMilliseconds), 1 / (count - 1));

  final chosen = <FilmScene>[];
  var limit = before.length;
  for (var step = 0; step < count; step++) {
    final wanted = _nearest.inMilliseconds * math.pow(growth, step);
    // Leaves enough of them for the steps that follow.
    final first = count - 1 - step;
    var best = limit - 1;
    var bestCost = double.infinity;
    for (var i = limit - 1; i >= first; i--) {
      final scene = before[i];
      var cost = (math.log(away(scene) / wanted)).abs();
      for (final other in chosen) {
        final difference = scene.look.differenceFrom(other.look);
        if (difference < _alike) cost += (1 - difference / _alike) * 1.2;
      }
      if (cost < bestCost) {
        best = i;
        bestCost = cost;
      }
    }
    chosen.add(before[best]);
    limit = best;
  }
  return [...chosen.reversed];
}

/// Which of [scenes] to give up so that [most] are left: those with others
/// close by, the more readily the further they are from [position].
List<FilmScene> scenesToDrop(Duration position, List<FilmScene> scenes, {required int most}) {
  final left = [...scenes];
  final dropped = <FilmScene>[];
  while (left.length > math.max(2, most)) {
    var at = 1;
    var least = double.infinity;
    for (var i = 1; i < left.length - 1; i++) {
      final gap = (left[i + 1].time - left[i - 1].time).inMilliseconds;
      final away = (position - left[i].time).inMilliseconds.abs();
      final worth = gap / (away + 30000);
      if (worth < least) {
        at = i;
        least = worth;
      }
    }
    dropped.add(left.removeAt(at));
  }
  return dropped;
}
