import 'dart:math' as math;

import '../media/media_item.dart';
import '../media/title_copies.dart';
import '../utils/app_logger.dart';

/// A server that can name a few of its titles at random.
abstract interface class RandomTitlesSource {
  /// Up to [limit] films and series of each of [libraryIds] that have a
  /// backdrop, one list for each library.
  Future<List<List<MediaItem>>> fetchRandomTitles(List<String> libraryIds, {required int limit});
}

/// Titles to drift through, each with one of its backdrops. Goes on for ever.
///
/// Only backdrops of films and series are used, never the still of an episode:
/// those can give away what someone has not seen yet.
class ScenePool {
  ScenePool({required this.fetch, math.Random? random}) : _random = random ?? math.Random();

  final Future<List<List<MediaItem>>> Function() fetch;
  final math.Random _random;

  final List<MediaItem> _ahead = [];
  String? _last;

  /// The picture each title showed last.
  final Map<String, String> _shown = {};

  /// Null when there is nothing to show, or the server does not answer.
  Future<({MediaItem item, String picture})?> next() async {
    if (_ahead.isEmpty) {
      try {
        _ahead.addAll(takeTurns(await fetch(), _random));
      } catch (error, stackTrace) {
        appLogger.w('Screensaver: no titles', error: error, stackTrace: stackTrace);
      }
      // The same one twice in a row would look stuck.
      if (_ahead.length > 1 && _ahead.first.id == _last) _ahead.add(_ahead.removeAt(0));
    }
    if (_ahead.isEmpty) return null;
    final item = _ahead.removeAt(0);
    _last = item.id;
    final pictures = item.heroBackdropPaths;
    final others = pictures.where((path) => path != _shown[item.id]).toList();
    final picture = (others.isEmpty ? pictures : others)[_random.nextInt(math.max(1, others.length))];
    _shown[item.id] = picture;
    return (item: item, picture: picture);
  }

  /// One of each library in turn, so that forty series are not drowned by
  /// thousands of films. A title in two libraries comes once.
  static List<MediaItem> takeTurns(List<List<MediaItem>> libraries, math.Random random) {
    final names = <(String, int?)>{};
    final piles = [
      for (final library in libraries)
        [
          for (final item in library)
            if (item.heroBackdropPaths.isNotEmpty && names.add((foldTitle(item.title ?? item.id), item.year))) item,
        ],
    ]..shuffle(random);
    return [
      for (var turn = 0; turn < piles.fold(0, (most, pile) => math.max(most, pile.length)); turn++)
        for (final pile in piles)
          if (turn < pile.length) pile[turn],
    ];
  }
}
