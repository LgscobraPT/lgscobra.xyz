import 'package:flutter/foundation.dart';

import '../media/media_kind.dart';
import '../models/catalog/catalog_item.dart';
import '../services/catalog/seerr_catalog_source.dart';
import 'request_desk.dart';
import 'watchlist_entry.dart';

/// A genre that can be chosen for the pile. TMDB counts films and series
/// apart: action is one number for films and another for series, and some
/// genres exist for one of them alone.
@immutable
class PileGenre {
  const PileGenre._(this.movie, this.show);

  PileGenre.ofMovie(int id) : this._(id, _showFor[id]);

  /// The first film genre stands for its series genre: "Action & Adventure" is
  /// the counterpart of action, not of adventure.
  PileGenre.ofShow(int id)
    : this._(_showFor.entries.where((pair) => pair.value == id).map((pair) => pair.key).firstOrNull, id);

  static PileGenre? parse(String key) {
    final id = int.tryParse(key.substring(key.isEmpty ? 0 : 1));
    return switch (key.isEmpty ? '' : key[0]) {
      'm' when id != null => PileGenre.ofMovie(id),
      's' when id != null => PileGenre.ofShow(id),
      _ => null,
    };
  }

  static const _showFor = {
    28: 10759, // Action
    12: 10759, // Adventure
    16: 16, // Animation
    35: 35, // Comedy
    80: 80, // Crime
    99: 99, // Documentary
    18: 18, // Drama
    10751: 10751, // Family
    878: 10765, // Science fiction
    14: 10765, // Fantasy
    9648: 9648, // Mystery
    10752: 10768, // War
    37: 37, // Western
  };

  final int? movie;
  final int? show;

  String get key => movie == null ? 's$show' : 'm$movie';

  /// The number [kind] is asked for with; null where there is no such genre.
  /// Anime goes by the film's, as [RequestDesk.browse] does.
  int? idFor(BrowseKind kind) => switch (kind) {
    BrowseKind.movies => movie,
    BrowseKind.shows => show,
    BrowseKind.anime => show == null ? null : movie,
    _ => movie ?? show,
  };

  bool has(CatalogItem item) => item.genreIds?.contains(item.kind == MediaKind.movie ? movie : show) ?? false;

  @override
  bool operator ==(Object other) => other is PileGenre && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

/// What the pile deals: everything, or only films, series or anime, and of
/// those all genres or the chosen ones.
@immutable
class PileChoice {
  const PileChoice({this.only = BrowseKind.all, this.genres = const {}});

  factory PileChoice.fromList(List<String> saved) => PileChoice(
    only: BrowseKind.values.asNameMap()[saved.firstOrNull] ?? BrowseKind.all,
    genres: {for (final key in saved.skip(1)) ?PileGenre.parse(key)},
  );

  static const kinds = [BrowseKind.movies, BrowseKind.shows, BrowseKind.anime];

  /// Films made for television say nothing about what they are like.
  static const _tvMovie = 10770;

  /// Animation, documentaries and westerns: all anime is the first, and hardly
  /// any the others.
  static const _notForAnime = {16, 99, 37};

  final BrowseKind only;

  /// Empty for all of them.
  final Set<PileGenre> genres;

  List<String> toList() => [only.name, for (final genre in genres) genre.key];

  /// The kinds it deals, with the genres of each; none for all genres.
  Map<BrowseKind, Set<int>> get lists => {
    for (final kind in only == BrowseKind.all ? kinds : [only])
      if (genres.isEmpty)
        kind: const {}
      else if ({for (final genre in genres) ?genre.idFor(kind)} case final ids when ids.isNotEmpty)
        kind: ids,
  };

  /// Whether [item] is of a chosen kind. As everywhere in the app, anime is
  /// neither a film nor a series.
  bool fits(CatalogItem item) {
    if (only == BrowseKind.all) return true;
    final entry = WatchlistEntry.fromCatalogItem(item);
    return switch (only) {
      BrowseKind.movies => entry.kind == MediaKind.movie && !entry.anime,
      BrowseKind.shows => entry.kind == MediaKind.show && !entry.anime,
      _ => entry.anime,
    };
  }

  /// The same for another kind, without the genres it does not have.
  PileChoice of(BrowseKind only) => PileChoice(
    only: only,
    genres: {
      for (final genre in genres)
        if (only == BrowseKind.shows)
          ?switch (genre.show) {
            final show? => PileGenre.ofShow(show),
            null => null,
          }
        else if (genre.movie != null &&
            genre.idFor(only) != null &&
            !(only == BrowseKind.anime && _notForAnime.contains(genre.movie)))
          genre,
    },
  );

  PileChoice toggle(PileGenre genre) =>
      PileChoice(only: only, genres: genres.contains(genre) ? ({...genres}..remove(genre)) : {...genres, genre});

  /// The genres there are to choose from, named as Jellyseerr does.
  List<({PileGenre genre, String name})> options(Map<MediaKind, List<CatalogGenre>> known) => [
    if (only == BrowseKind.shows)
      for (final genre in known[MediaKind.show] ?? const <CatalogGenre>[])
        (genre: PileGenre.ofShow(genre.id), name: genre.name)
    else
      for (final genre in known[MediaKind.movie] ?? const <CatalogGenre>[])
        if (genre.id != _tvMovie)
          if (only != BrowseKind.anime ||
              (PileGenre._showFor.containsKey(genre.id) && !_notForAnime.contains(genre.id)))
            (genre: PileGenre.ofMovie(genre.id), name: genre.name),
  ];

  @override
  bool operator ==(Object other) => other is PileChoice && other.only == only && setEquals(other.genres, genres);

  @override
  int get hashCode => Object.hash(only, Object.hashAllUnordered(genres));
}
