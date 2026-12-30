import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/catalog/catalog_item.dart';
import 'package:plezy/watchlist/library_titles.dart';
import 'package:plezy/watchlist/watchlist_entry.dart';

void main() {
  final library = LibraryTitles([
    const LibraryTitle(
      id: 'dune',
      kind: MediaKind.movie,
      names: ['Dune'],
      year: 2021,
      ids: CatalogItemIds(tmdb: 438631),
    ),
    const LibraryTitle(
      id: 'chihiro',
      kind: MediaKind.movie,
      names: ['A Viagem de Chihiro', '千と千尋の神隠し'],
      year: 2001,
      ids: CatalogItemIds(tmdb: 129),
    ),
    const LibraryTitle(id: 'frieren', kind: MediaKind.show, names: ['Frieren'], year: 2023, ids: CatalogItemIds()),
  ]);

  String? idOf(
    MediaKind kind,
    String title, {
    int? year,
    CatalogItemIds ids = const CatalogItemIds(),
    bool anime = false,
  }) => library.find(WatchlistEntry(kind: kind, title: title, year: year, ids: ids, anime: anime))?.id;

  test('an id decides, whatever the title is called', () {
    expect(idOf(MediaKind.movie, 'Spirited Away', ids: const CatalogItemIds(tmdb: 129)), 'chihiro');
    expect(idOf(MediaKind.show, 'Spirited Away', ids: const CatalogItemIds(tmdb: 129)), isNull);
  });

  test('a name needs a matching year and no other id', () {
    expect(idOf(MediaKind.movie, 'dune', year: 2021), 'dune');
    expect(idOf(MediaKind.movie, 'Dune', year: 1984), isNull);
    expect(idOf(MediaKind.movie, 'Dune', year: 2021, ids: const CatalogItemIds(tmdb: 1)), isNull);
  });

  test('a season of an anime is found under its series', () {
    expect(idOf(MediaKind.show, 'Frieren Season 2', year: 2026, anime: true), 'frieren');
    expect(idOf(MediaKind.show, 'Frieren Season 2', year: 2026), isNull);
  });

  test('ids of the anime plugins count', () {
    final ids = libraryIdsOf({'Tmdb': '209867', 'AniList': '154587', 'MyAnimeList': '52991'});
    expect((ids.tmdb, ids.anilist, ids.mal), (209867, 154587, 52991));
  });

  test('films of one saga are found through any of them', () {
    const none = CatalogItemIds();
    final films = LibraryTitles(const [
      LibraryTitle(id: 'one', kind: MediaKind.movie, names: ['One'], year: 2001, ids: none, saga: '9'),
      LibraryTitle(id: 'alone', kind: MediaKind.movie, names: ['Alone'], year: 2002, ids: none),
      LibraryTitle(id: 'two', kind: MediaKind.movie, names: ['Two'], year: 2003, ids: none, saga: '9'),
    ]);
    expect(films.sagaOf('two').map((title) => title.id), ['one', 'two']);
    expect(films.sagaOf('alone'), isEmpty);
    expect(films.sagaOf('unknown'), isEmpty);
    expect(librarySagaOf({'Tmdb': '1', 'TmdbCollection': '9'}), '9');
    expect(librarySagaOf({'Tmdb': '1', 'TmdbCollection': ''}), isNull);
  });
}
