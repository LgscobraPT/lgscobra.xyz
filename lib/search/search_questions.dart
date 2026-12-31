import 'dart:async';
import 'dart:math' as math;

import '../media/media_item.dart';
import '../media/media_kind.dart';
import '../media/media_person.dart';
import '../media/media_server_client.dart';
import '../services/data_aggregation_service.dart';
import '../utils/app_logger.dart';
import '../utils/media_server_http_client.dart';
import 'search_answer.dart';
import 'search_wish.dart';
import 'title_index.dart';

/// Asks the server what this device cannot tell about a search: episodes,
/// people and what they are in, titles like another.
class SearchQuestions {
  const SearchQuestions({required this._clients, required this._search});

  /// More people than this by one name, and none of them is meant.
  static const _mostNamesakes = 4;
  static const _mostPersonTitles = 300;
  static const _mostAlike = 24;

  final Iterable<MediaServerClient> Function() _clients;
  final Future<SearchAggregationResult> Function(String query, AbortController abort) _search;

  /// [result] is null when the words needed no search by name.
  Future<({ServerWord word, SearchAggregationResult? result})> ask(
    String query, {
    required TitleIndex? index,
    required AbortController abort,
  }) async {
    final wish = index == null ? SearchWish.none : SearchWish.of(query);
    // "Family" may be the name of something, "sad family films" is not.
    if (!wish.isEmpty && wish.rest.isEmpty && query.trim().contains(' ')) {
      return (word: const ServerWord(), result: null);
    }
    final (result, alike, named) = await (
      _search(query, abort),
      wish.asksForAlike ? _alike(wish.rest, index!) : Future.value(const <MediaItem>[]),
      wish.isEmpty || wish.rest.isEmpty || wish.asksForAlike
          ? Future.value(const <MediaPerson>[])
          : _people(wish.rest, abort),
    ).wait;

    var people = result.people;
    final about = wish.isEmpty ? query : wish.rest;
    final typed = SearchText(about);
    final byTitle = [
      index?.find(typed, limit: 1).firstOrNull?.fit ?? 0,
      for (final item in result.candidates) typed.fits(item.title),
    ].reduce(math.max);
    if (people.isEmpty && named.isEmpty && result.candidates.isEmpty && byTitle < SearchText.whole) {
      people = await _nearlyNamed(typed, about, abort);
    }

    ({MediaPerson person, List<MediaItem> titles})? meant;
    if (wish.isEmpty) {
      meant = await _meant(people, typed, over: byTitle, abort: abort);
    } else if (named.isNotEmpty) {
      meant = await _meant(named, typed, over: 0, abort: abort);
    }
    return (
      word: ServerWord(
        found: result.candidates,
        people: people,
        person: meant?.person,
        personTitles: meant?.titles,
        alike: alike,
      ),
      result: result,
    );
  }

  Future<List<MediaPerson>> _people(String name, AbortController abort, {int limit = defaultPeopleSearchLimit}) async {
    final found = await _clients().map((client) async {
      try {
        return await client.searchPeople(name, limit: limit, abort: abort);
      } catch (error) {
        appLogger.d('People could not be searched', error: error);
        return const <MediaPerson>[];
      }
    }).wait;
    return [for (final people in found) ...people];
  }

  /// People whose name is close to [text]: the server only knows whole words,
  /// so it is asked about the longest ones.
  Future<List<MediaPerson>> _nearlyNamed(SearchText typed, String text, AbortController abort) async {
    final words = [
      for (final word in text.split(RegExp(r'\s+')))
        if (word.length > 3) word,
    ]..sort((a, b) => b.length.compareTo(a.length));
    if (words.length < 2) return const [];
    final found = await words.take(2).map((word) => _people(word, abort)).wait;
    final ids = <String>{};
    return [
      for (final people in found)
        for (final person in people)
          if (typed.fits(person.name) > 0 && ids.add(person.globalKey)) person,
    ];
  }

  /// The one of [people] that is most likely meant: of the same name, the one
  /// with the most titles here.
  Future<({MediaPerson person, List<MediaItem> titles})?> _meant(
    List<MediaPerson> people,
    SearchText typed, {
    required double over,
    required AbortController abort,
  }) async {
    final fits = {for (final person in people) person: typed.fits(person.name)};
    final best = fits.values.fold(0.0, math.max);
    if (best <= 0 || best <= over) return null;
    final namesakes = [
      for (final MapEntry(key: person, value: fit) in fits.entries)
        if (fit >= math.min(best, best >= SearchText.exact ? best : SearchText.whole)) person,
    ];
    if (namesakes.length > _mostNamesakes) return null;
    final all = await namesakes.map((person) async => (person: person, titles: await _titlesOf(person, abort))).wait;
    all.sort((a, b) => b.titles.length.compareTo(a.titles.length));
    return all.first;
  }

  Future<List<MediaItem>> _titlesOf(MediaPerson person, AbortController abort) async {
    try {
      final client = _clients().where((client) => client.serverId == person.serverId).firstOrNull;
      final page = await client?.fetchPersonMediaPage(person.id, start: 0, size: _mostPersonTitles, abort: abort);
      return [
        for (final item in page?.items ?? const <MediaItem>[])
          if (item.kind == MediaKind.movie || item.kind == MediaKind.show) item,
      ];
    } catch (error) {
      appLogger.d('Titles of a person could not be listed', error: error);
      return const [];
    }
  }

  Future<List<MediaItem>> _alike(String name, TitleIndex index) async {
    final like = index.find(SearchText(name), limit: 1).firstOrNull?.title.item;
    if (like == null) return const [];
    try {
      final client = _clients().where((client) => client.serverId == like.serverId).firstOrNull;
      final hubs = await client?.fetchRelatedHubs(like.id, count: _mostAlike) ?? const [];
      return [for (final hub in hubs) ...hub.items.whereType<MediaItem>()];
    } catch (error) {
      appLogger.d('Titles like another could not be listed', error: error);
      return const [];
    }
  }
}
