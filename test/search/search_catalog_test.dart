import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/search/search_catalog.dart';
import 'package:plezy/search/search_wish.dart';
import 'package:plezy/search/title_index.dart';

SearchTitle _title(String title, List<String> genres, {int year = 1995, double rating = 7, int reads = 0}) =>
    SearchTitle(
      MediaItem(
        id: title,
        backend: MediaBackend.jellyfin,
        kind: MediaKind.movie,
        title: title,
        year: year,
        durationMs: 95 * 60000,
        artPath: '/art/$title',
        serverId: ServerId('home'),
      ).copyWith(rating: rating),
      genres: genres,
      reads: reads,
    );

class _Source implements SearchTitlesSource {
  int asked = 0;
  Object? error;

  @override
  Future<List<SearchTitle>> fetchSearchTitles(List<MediaLibrary> libraries) async {
    asked++;
    if (error case final error?) throw error;
    return [
      _title('Up', const ['comedy']),
    ];
  }
}

void main() {
  tearDown(() => LocaleSettings.setLocaleSync(AppLocale.en));

  // An idea that is not understood would lead to an empty page.
  for (final locale in [AppLocale.en, AppLocale.pt, AppLocale.ptPt]) {
    test('every idea is understood in ${locale.name}', () async {
      await LocaleSettings.setLocale(locale);
      final ideas = t.search.ideas;
      for (final idea in [
        ideas.comedies90s,
        ideas.thrillersShort,
        ideas.horrorUnseen,
        ideas.bestUnseen,
        ideas.funnyShort,
        ideas.scifiSeries,
        ideas.cry,
        ideas.trueStories,
        ideas.eighties,
        ideas.newMovies,
        ideas.kids,
        ideas.animeUnseen,
        ideas.short,
        ideas.crimeSeries,
        ideas.romcoms,
        ideas.war,
        ideas.documentaries,
        ideas.fantasy,
        ideas.recentAction,
        ideas.old,
        ideas.mysteries,
        ideas.bestAnime,
      ]) {
        final wish = SearchWish.of(idea);
        expect(wish.isEmpty, isFalse, reason: idea);
        expect(wish.rest, '', reason: idea);
      }
      final like = SearchWish.of(ideas.like(title: 'Inception'));
      expect(like.asksForAlike, isTrue);
      expect(like.rest, 'Inception');
    });
  }

  test('only ideas the server has something for are offered, each with its own picture', () {
    final index = TitleIndex([
      for (var i = 0; i < 6; i++) _title('Comedy $i', const ['comedy']),
      for (var i = 0; i < 6; i++) _title('War $i', const ['war'], year: 2020),
    ]);
    final ideas = SearchIdeas.of(index, now: DateTime(2026, 12, 31), limit: 12);
    final texts = [for (final idea in ideas) idea.text];
    expect(texts, contains(t.search.ideas.comedies90s));
    expect(texts, contains(t.search.ideas.war));
    expect(texts, isNot(contains(t.search.ideas.documentaries)));
    expect({for (final idea in ideas) idea.picture.item.id}, hasLength(ideas.length));
  });

  test('what the world reads about comes first', () {
    final index = TitleIndex([
      _title('Quiet', const [], rating: 9, year: 2026),
      _title('Talked about', const [], rating: 5, reads: 4000),
      _title('Talked about more', const [], rating: 5, reads: 9000),
    ]);
    final popular = SearchIdeas.popular(index, now: DateTime(2026, 12, 31));
    expect([for (final title in popular) title.item.title], ['Talked about more', 'Talked about', 'Quiet']);
  });

  test('the list is asked for once, and a failure leaves the last one', () async {
    final source = _Source();
    final catalog = SearchCatalog(
      source: () => source,
      libraries: () => [
        MediaLibrary(
          id: 'films',
          backend: MediaBackend.jellyfin,
          title: 'Films',
          kind: MediaKind.movie,
          serverId: ServerId('home'),
        ),
      ],
    );
    expect(await catalog.load(), isTrue);
    expect(await catalog.load(), isFalse);
    expect(source.asked, 1);
    source.error = StateError('away');
    expect(await catalog.load(again: true), isFalse);
    expect(catalog.index?.titles, hasLength(1));
    catalog.forget();
    expect(catalog.index, isNull);
  });
}
