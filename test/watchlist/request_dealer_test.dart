import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/catalog/catalog_item.dart';
import 'package:plezy/services/seerr/seerr_client.dart';
import 'package:plezy/watchlist/request_dealer.dart';
import 'package:plezy/watchlist/request_desk.dart';

/// Lists of [pages] pages with five titles each. The orders of a kind hold the
/// same titles, a genre brings its own.
class _Titles {
  _Titles({this.pages = 40, this.genreIds = const []});

  final int pages;
  final List<int> genreIds;
  final asked = <String>[];
  bool offline = false;
  String? broken;

  static CatalogItem _title(BrowseKind kind, int id) => CatalogItem(
    source: CatalogSourceId.seerr,
    kind: kind == BrowseKind.movies ? MediaKind.movie : MediaKind.show,
    title: '${kind.name} $id',
    ids: CatalogItemIds(tmdb: id),
  );

  Future<TitlePage> browse(BrowseKind kind, {int page = 1, int? genre, SeerrOrder order = SeerrOrder.popular}) async {
    final name = '${kind.name}/${genre ?? order.name}=$page';
    asked.add(name);
    if (offline || name == broken) throw StateError(name);
    // Each order walks through the same titles from another place.
    final from = genre != null ? genre * 100000 : (kind == BrowseKind.anime ? 5000000 : 0);
    final shift = genre == null ? order.index * 7 : 0;
    return (
      items: [for (var i = 0; i < 5; i++) _title(kind, from + 1 + ((page - 1) * 5 + i + shift * 5) % (pages * 5))],
      more: page < pages,
    );
  }

  Future<List<int>> genres(MediaKind kind) async {
    if (offline) throw StateError('genres');
    return genreIds;
  }
}

void main() {
  late Set<String> answers;
  late List<String> places;

  setUp(() {
    answers = {};
    places = [];
  });

  RequestDealer dealer(_Titles titles, {int seed = 1, bool Function(CatalogItem)? wanted}) => RequestDealer(
    browse: titles.browse,
    genres: titles.genres,
    wanted: wanted ?? (_) => true,
    answered: () => answers,
    places: places,
    savePlaces: (now) => places = now,
    random: Random(seed),
  );

  /// Answers every card until there are none, or [atMost] were dealt.
  Future<List<String>> play(RequestDealer dealer, {int? atMost}) async {
    final dealt = <String>[];
    while (atMost == null || dealt.length < atMost) {
      final cards = await dealer.deal();
      if (cards.isEmpty) break;
      for (final card in cards) {
        dealt.add(card.identityKey);
        answers.add(card.identityKey);
      }
    }
    return dealt;
  }

  test('deals every title of every list once, then those of the genres', () async {
    final dealt = await play(dealer(_Titles(genreIds: [1, 2])));
    expect(dealt.toSet(), hasLength(dealt.length));
    // 200 films, series and anime each, and twice 200 for the genres of both.
    expect(dealt, hasLength(3 * 200 + 2 * 2 * 200));
  });

  test('goes on for thousands of cards over many visits without a repeat', () async {
    final titles = _Titles(pages: 500);
    final dealt = <String>[];
    for (var visit = 0; visit < 20; visit++) {
      dealt.addAll(await play(dealer(titles, seed: visit), atMost: 250));
    }
    expect(dealt.length, greaterThanOrEqualTo(5000));
    expect(dealt.toSet(), hasLength(dealt.length));
  });

  test('begins the next visit where there are titles left', () async {
    final titles = _Titles(pages: 500);
    await play(dealer(titles), atMost: 1500);
    Future<int> pagesRead() async {
      titles.asked.clear();
      expect(await dealer(titles, seed: 3).deal(), isNotEmpty);
      return titles.asked.length;
    }

    final kept = await pagesRead();
    places = [];
    // Without its places it goes again through all that has been answered.
    expect(await pagesRead(), greaterThan(kept * 4));
  });

  test('cards that were dealt but not answered come back on the next visit', () async {
    final titles = _Titles(pages: 3);
    final first = (await dealer(titles).deal()).map((card) => card.identityKey);
    expect(await play(dealer(titles, seed: 2)), containsAll(first));
  });

  test('no answer is not the end', () async {
    final titles = _Titles(pages: 2)..offline = true;
    final cards = dealer(titles);
    await expectLater(cards.deal(), throwsStateError);
    titles.offline = false;
    expect(await play(cards), hasLength(30));
    titles.offline = true;
    final again = dealer(titles);
    await expectLater(again.deal(), throwsStateError);
  });

  test('a page that cannot be read does not stop the pile', () async {
    final titles = _Titles(pages: 6)..broken = 'movies/popular=2';
    final dealt = await play(dealer(titles));
    expect(dealt.toSet(), hasLength(dealt.length));
    expect(dealt, hasLength(90));
  });

  test('passes over what is not wanted, however much of it there is', () async {
    final cards = await dealer(_Titles(), wanted: (item) => item.ids.tmdb! % 200 > 190).deal();
    expect(cards, isNotEmpty);
    expect(cards.every((card) => card.ids.tmdb! % 200 > 190), isTrue);
  });

  test('never asks for a page TMDB does not have', () async {
    final titles = _Titles(pages: 900);
    places = ['movies/popular=499', 'shows/popular=9999', 'broken'];
    await play(dealer(titles), atMost: 4000);
    final pages = titles.asked.map((name) => int.parse(name.split('=').last));
    expect(pages.reduce(max), lessThanOrEqualTo(RequestDealer.lastPage));
  });
}
