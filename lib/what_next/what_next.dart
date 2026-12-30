import '../media/media_item.dart';
import '../media/media_item_types.dart';

/// Why a film is offered after another one.
enum NextReason {
  /// It goes on where the other one stopped.
  sequel,

  /// Another part of the same story, from before.
  saga,

  /// The server finds the two alike.
  alike,

  /// The same, for a film that shares a genre and is not the first of its kind.
  genre,
  watchlist,
  director,
  cast,
}

/// A film to go on with. [name] completes the reason: the film, the person or
/// the genre that the two have in common.
typedef NextPick = ({MediaItem film, NextReason reason, String? name});

/// Films a person had a part in.
typedef FilmsWith = ({String name, List<MediaItem> films});

/// What a film ends with: itself, and what to watch after it.
class WhatNext {
  const WhatNext({required this.film, required this.picks});

  final MediaItem film;
  final List<NextPick> picks;
}

/// The films to offer after [film], the best answer first and each for a
/// reason of its own as far as that goes. Nothing the viewer has seen, unless
/// they have seen it all.
List<NextPick> pickNextFilms(
  MediaItem film, {
  List<MediaItem> saga = const [],
  List<MediaItem> alike = const [],
  List<MediaItem> watchlist = const [],
  FilmsWith? director,
  FilmsWith? lead,
  int limit = 4,
}) {
  final picks = <NextPick>[];
  final taken = {film.id};
  bool isNew(MediaItem item) => item.isMovie && !taken.contains(item.id) && item.isUnwatchedOrInProgress;
  void take(MediaItem? item, NextReason reason, [String? name]) {
    if (item == null || picks.length >= limit) return;
    taken.add(item.id);
    picks.add((film: item, reason: reason, name: name));
  }

  final story = [...saga]..sort((a, b) => _releasedOn(a).compareTo(_releasedOn(b)));
  final here = story.indexWhere((item) => item.id == film.id);
  final sequel = story.skip(here + 1).where(isNew).firstOrNull;
  if (here >= 0 && sequel != null) {
    take(sequel, NextReason.sequel);
  } else {
    take(story.where(isNew).firstOrNull, NextReason.saga);
  }
  take(alike.where(isNew).firstOrNull, NextReason.alike, film.title);
  take(_closest(watchlist.where(isNew), film), NextReason.watchlist);
  if (director != null) take(_best(director.films.where(isNew)), NextReason.director, director.name);
  if (lead != null) take(_best(lead.films.where(isNew)), NextReason.cast, lead.name);

  final named = <String>{};
  for (final item in alike.where(isNew).toList()) {
    final genre = _shared(item, film).where((genre) => !named.contains(genre)).firstOrNull;
    if (genre == null) {
      take(item, NextReason.alike, film.title);
    } else {
      named.add(genre);
      take(item, NextReason.genre, genre);
    }
  }
  if (picks.isNotEmpty) return picks;
  return [
    for (final item in alike.where((item) => item.isMovie && item.id != film.id).take(limit))
      (film: item, reason: NextReason.alike, name: film.title),
  ];
}

/// Sorts by the day a film came out, or by its year where that is all there is.
String _releasedOn(MediaItem item) => item.originallyAvailableAt ?? '${item.year ?? 9999}-12-31';

Iterable<String> _shared(MediaItem a, MediaItem b) => (a.genres ?? const []).where((b.genres ?? const []).contains);

MediaItem? _best(Iterable<MediaItem> films) => _highest(films, (item) => item.rating ?? 0);

/// Of what someone means to watch anyway, what goes with [film].
MediaItem? _closest(Iterable<MediaItem> films, MediaItem film) =>
    _highest(films, (item) => _shared(item, film).length.toDouble());

/// The first of those that score highest.
MediaItem? _highest(Iterable<MediaItem> films, double Function(MediaItem item) score) {
  MediaItem? best;
  var most = double.negativeInfinity;
  for (final item in films) {
    final its = score(item);
    if (its > most) (best, most) = (item, its);
  }
  return best;
}
