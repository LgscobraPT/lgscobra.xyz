import 'dart:math' as math;

import '../i18n/strings.g.dart';
import '../media/media_item.dart';
import '../media/media_library.dart';
import '../services/trackers/future_coalescer.dart';
import '../utils/app_logger.dart';
import 'search_wish.dart';
import 'title_index.dart';

/// A server that can list all it holds for searching on this device.
abstract interface class SearchTitlesSource {
  Future<List<SearchTitle>> fetchSearchTitles(List<MediaLibrary> libraries);
}

/// The [TitleIndex] of the server, kept fresh while it is used.
class SearchCatalog {
  SearchCatalog({required this._source, required this._libraries});

  static const _goodFor = Duration(minutes: 10);

  final SearchTitlesSource? Function() _source;

  /// Those that may be searched; hidden ones are not among them.
  final List<MediaLibrary> Function() _libraries;

  final FutureCoalescer<bool> _loading = FutureCoalescer();
  DateTime? _loadedAt;
  String? _loadedFor;

  /// Null until the server has answered once.
  TitleIndex? index;

  /// Whether there is a new [index]. Never throws: without one, the server is
  /// asked about every search as before.
  Future<bool> load({bool again = false}) {
    final libraries = _libraries();
    final wanted = libraries.map((library) => library.globalKey).join('|');
    final loadedAt = _loadedAt;
    if (!again && wanted == _loadedFor && loadedAt != null && DateTime.now().difference(loadedAt) < _goodFor) {
      return Future.value(false);
    }
    return _loading.run(() async {
      final source = _source();
      if (source == null || libraries.isEmpty) return false;
      try {
        index = TitleIndex(await source.fetchSearchTitles(libraries));
        _loadedAt = DateTime.now();
        _loadedFor = wanted;
        return true;
      } catch (error, stackTrace) {
        appLogger.w('Titles to search could not be listed', error: error, stackTrace: stackTrace);
        return false;
      }
    });
  }

  void forget() {
    index = null;
    _loadedAt = null;
    _loadedFor = null;
  }
}

/// Something to search for, in the words someone would type, with a title
/// whose picture stands for it.
class SearchIdea {
  const SearchIdea({required this.text, required this.picture});

  final String text;
  final SearchTitle picture;
}

/// What to suggest to someone who has not typed anything yet.
class SearchIdeas {
  const SearchIdeas._();

  static const _fewest = 4;

  /// Titles the world is reading about, then recent and well rated ones; all
  /// with a wide picture.
  static List<SearchTitle> popular(TitleIndex index, {required DateTime now, int limit = 7}) {
    double fresh(SearchTitle title) {
      final age = math.max(0, now.year - (title.item.year ?? now.year - 20));
      return title.weight * 2 - math.min(age, 20) * 0.35 - (title.item.isWatched ? 2 : 0);
    }

    final names = <String>{};
    final ranked = [...index.titles.where((title) => hasPicture(title.item))]
      ..sort((a, b) {
        final byReads = b.reads.compareTo(a.reads);
        return byReads != 0 ? byReads : fresh(b).compareTo(fresh(a));
      });
    return ranked.where((title) => names.add(foldWords(title.item.title ?? ''))).take(limit).toList();
  }

  static bool hasPicture(MediaItem item) => item.heroArtCandidates(containerAspectRatio: 16 / 9).isNotEmpty;

  /// Those [index] has something for, in another order every day. None shows
  /// the same picture as another.
  static List<SearchIdea> of(
    TitleIndex index, {
    required DateTime now,
    int limit = 8,
    Iterable<String> taken = const [],
  }) {
    final phrases = _phrases();
    // One that is like something they know comes along when there is one.
    final known = [
      for (final title in index.titles)
        if (title.item.isWatched && title.item.lastViewedAt != null && (title.item.rating ?? 0) >= 7) title,
    ]..sort((a, b) => b.item.lastViewedAt!.compareTo(a.item.lastViewedAt!));

    final day = now.difference(DateTime(2020)).inDays;
    final order = List.of(phrases)..shuffle(math.Random(day));
    final pictures = {...taken};
    final ideas = <SearchIdea>[];
    if (known.firstOrNull case final title? when hasPicture(title.item) && pictures.add(title.item.id)) {
      ideas.add(
        SearchIdea(
          text: t.search.ideas.like(title: title.item.title ?? ''),
          picture: title,
        ),
      );
    }
    for (final phrase in order) {
      if (ideas.length >= limit) break;
      final found = SearchWish.of(phrase, now: now).pick(index.titles);
      if (found.length < _fewest) continue;
      final picture = found.where((title) => hasPicture(title.item) && !pictures.contains(title.item.id)).firstOrNull;
      if (picture == null) continue;
      pictures.add(picture.item.id);
      ideas.add(SearchIdea(text: phrase, picture: picture));
    }
    return ideas;
  }

  static List<String> _phrases() => [
    t.search.ideas.comedies90s,
    t.search.ideas.thrillersShort,
    t.search.ideas.horrorUnseen,
    t.search.ideas.bestUnseen,
    t.search.ideas.funnyShort,
    t.search.ideas.scifiSeries,
    t.search.ideas.cry,
    t.search.ideas.trueStories,
    t.search.ideas.eighties,
    t.search.ideas.newMovies,
    t.search.ideas.kids,
    t.search.ideas.animeUnseen,
    t.search.ideas.short,
    t.search.ideas.crimeSeries,
    t.search.ideas.romcoms,
    t.search.ideas.war,
    t.search.ideas.documentaries,
    t.search.ideas.fantasy,
    t.search.ideas.recentAction,
    t.search.ideas.old,
    t.search.ideas.mysteries,
    t.search.ideas.bestAnime,
  ];
}
