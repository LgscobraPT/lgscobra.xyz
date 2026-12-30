import 'dart:async';

import '../media/media_item.dart';
import '../media/media_item_types.dart';
import '../media/media_kind.dart';
import '../media/media_server_client.dart';
import '../utils/app_logger.dart';
import '../watchlist/library_titles.dart';
import '../watchlist/watchlist_entry.dart';
import 'what_next.dart';

/// Asks the server what goes well after a film.
class NextFilmFinder {
  const NextFilmFinder({required this.client, this.titles, this.watchlist = const [], this.freshen});

  final MediaServerClient client;

  /// Knows the sagas, and which wanted titles are on the server.
  final ServerTitles? titles;
  final List<WatchlistEntry> watchlist;

  /// Brings a film up to date with what was watched in this session.
  final List<MediaItem> Function(List<MediaItem> films)? freshen;

  static const _alikeLimit = 16;
  static const _filmographyLimit = 40;
  static const _wantedLimit = 40;

  /// One slow answer must not hold back the others.
  static const _patience = Duration(seconds: 6);

  /// Null when there is nothing to offer.
  Future<WhatNext?> after(MediaItem film) async {
    // The player can have it from a list, without its people.
    final known = await _orElse(client.fetchItem(film.id), null) ?? film;
    final (saga, alike, wanted, director, lead) = await (
      _orElse(_sagaOf(known), const <MediaItem>[]),
      _orElse(_alike(known), const <MediaItem>[]),
      _orElse(_wanted(known), const <MediaItem>[]),
      _orElse(_filmsWith(_directorOf(known)), null),
      _orElse(_filmsWith(_leadOf(known)), null),
    ).wait;
    final picks = pickNextFilms(
      known,
      saga: _fresh(saga),
      alike: _fresh(alike),
      watchlist: _fresh(wanted),
      director: director == null ? null : (name: director.name, films: _fresh(director.films)),
      lead: lead == null ? null : (name: lead.name, films: _fresh(lead.films)),
    );
    return picks.isEmpty ? null : WhatNext(film: known, picks: await _withGenres(picks));
  }

  /// Lists come without the genres, which the page shows.
  Future<List<NextPick>> _withGenres(List<NextPick> picks) async {
    final bare = [
      for (final pick in picks)
        if (pick.film.genres == null) pick.film.id,
    ];
    if (bare.isEmpty) return picks;
    final full = {for (final film in _fresh(await _named(bare, const []))) film.id: film};
    return [for (final pick in picks) (film: full[pick.film.id] ?? pick.film, reason: pick.reason, name: pick.name)];
  }

  /// The films [ids] with all that is known of them, or [otherwise].
  Future<List<MediaItem>> _named(List<String> ids, List<MediaItem> otherwise) async {
    final films = await _orElse(titles?.items(ids) ?? Future.value(const <MediaItem>[]), const <MediaItem>[]);
    return films.isEmpty ? otherwise : films;
  }

  List<MediaItem> _fresh(List<MediaItem> films) => freshen?.call(films) ?? films;

  Future<T> _orElse<T>(Future<T> asked, T otherwise) async {
    try {
      return await asked.timeout(_patience);
    } catch (error) {
      appLogger.d('What next: one source did not answer', error: error);
      return otherwise;
    }
  }

  Future<List<MediaItem>> _sagaOf(MediaItem film) async {
    final titles = this.titles;
    final library = await titles?.load();
    if (titles == null || library == null) return const [];
    return titles.items([for (final title in library.sagaOf(film.id)) title.id]);
  }

  Future<List<MediaItem>> _alike(MediaItem film) async {
    final found = [
      for (final hub in await client.fetchRelatedHubs(film.id, count: _alikeLimit))
        for (final item in hub.items)
          if (item.isMovie) item,
    ];
    return _named([for (final item in found) item.id], found);
  }

  Future<List<MediaItem>> _wanted(MediaItem film) async {
    final titles = this.titles;
    final films = watchlist.where((entry) => entry.kind == MediaKind.movie).toList();
    if (titles == null || films.isEmpty) return const [];
    final library = await titles.load();
    if (library == null) return const [];
    final ids = {for (final entry in films) ?library.find(entry)?.id}..remove(film.id);
    return titles.items(ids.take(_wantedLimit).toList());
  }

  Future<FilmsWith?> _filmsWith(({String id, String name})? person) async {
    if (person == null) return null;
    final page = await client.fetchPersonMediaPage(person.id, start: 0, size: _filmographyLimit);
    return (name: person.name, films: page.items.where((item) => item.isMovie).toList());
  }

  static ({String id, String name})? _directorOf(MediaItem film) {
    final people = film.raw?['People'];
    if (people is! List) return null;
    for (final person in people) {
      if (person case {'Type': 'Director', 'Id': final String id, 'Name': final String name}) {
        return (id: id, name: name);
      }
    }
    return null;
  }

  static ({String id, String name})? _leadOf(MediaItem film) {
    final lead = film.roles?.firstOrNull;
    final id = lead?.id;
    return lead == null || id == null || lead.tag.isEmpty ? null : (id: id, name: lead.tag);
  }
}
