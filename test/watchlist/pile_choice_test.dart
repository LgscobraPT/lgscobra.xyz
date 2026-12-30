import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/services/catalog/seerr_catalog_source.dart';
import 'package:plezy/watchlist/pile_choice.dart';
import 'package:plezy/watchlist/request_desk.dart';

void main() {
  const known = {
    MediaKind.movie: [
      CatalogGenre(id: 28, name: 'Action'),
      CatalogGenre(id: 12, name: 'Adventure'),
      CatalogGenre(id: 16, name: 'Animation'),
      CatalogGenre(id: 27, name: 'Horror'),
      CatalogGenre(id: 10770, name: 'TV Movie'),
    ],
    MediaKind.show: [CatalogGenre(id: 10759, name: 'Action & Adventure'), CatalogGenre(id: 10764, name: 'Reality')],
  };
  List<String> names(BrowseKind only) => [for (final option in PileChoice(only: only).options(known)) option.name];

  test('offers the genres each kind has', () {
    expect(names(BrowseKind.all), ['Action', 'Adventure', 'Animation', 'Horror']);
    expect(names(BrowseKind.movies), ['Action', 'Adventure', 'Animation', 'Horror']);
    expect(names(BrowseKind.shows), ['Action & Adventure', 'Reality']);
    expect(names(BrowseKind.anime), ['Action', 'Adventure']);
  });

  test('takes the genres along to another kind where it has them', () {
    final all = PileChoice(genres: {PileGenre.ofMovie(12), PileGenre.ofMovie(27)});
    expect(all.lists, {
      BrowseKind.movies: {12, 27},
      BrowseKind.shows: {10759},
      BrowseKind.anime: {12},
    });
    final shows = all.of(BrowseKind.shows);
    expect(shows.lists, {
      BrowseKind.shows: {10759},
    });
    // The chip that is lit is one of those on offer.
    expect(shows.options(known).map((option) => option.genre), containsAll(shows.genres));
    expect(PileChoice(only: BrowseKind.shows, genres: {PileGenre.ofShow(10764)}).of(BrowseKind.movies).genres, isEmpty);
    expect(PileChoice(genres: {PileGenre.ofMovie(16)}).of(BrowseKind.anime).genres, isEmpty);
  });

  test('is kept, whatever stands in the settings', () {
    final choice = PileChoice(only: BrowseKind.shows, genres: {PileGenre.ofShow(10759), PileGenre.ofShow(10764)});
    expect(PileChoice.fromList(choice.toList()), choice);
    expect(PileChoice.fromList(const []), const PileChoice());
    expect(PileChoice.fromList(const ['nonsense', '', 'x', 'm', 'mx']), const PileChoice());
  });
}
