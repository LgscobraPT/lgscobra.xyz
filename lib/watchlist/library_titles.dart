import '../media/media_item.dart';
import '../media/media_kind.dart';
import '../media/title_copies.dart';
import '../models/catalog/catalog_item.dart';
import '../services/trackers/future_coalescer.dart';
import '../utils/app_logger.dart';
import '../utils/external_ids.dart';
import '../utils/title_match_candidates.dart';
import 'watchlist_entry.dart';

/// A film or series on the server, with what it takes to recognise it.
class LibraryTitle {
  const LibraryTitle({
    required this.id,
    required this.kind,
    required this.names,
    required this.ids,
    this.year,
    this.saga,
  });

  final String id;
  final MediaKind kind;
  final List<String> names;
  final CatalogItemIds ids;
  final int? year;

  /// Shared by the films of one series of films; null for a film on its own.
  final String? saga;
}

/// A server that can list everything it holds in one answer.
abstract interface class LibraryTitlesSource {
  Future<List<LibraryTitle>> fetchLibraryTitles();
  Future<List<MediaItem>> fetchTitlesById(List<String> ids);
}

/// The server's [LibraryTitles], asked for once for every page that needs them.
class ServerTitles {
  ServerTitles(this._server);

  static const _goodFor = Duration(minutes: 5);

  final LibraryTitlesSource? Function() _server;
  final FutureCoalescer<LibraryTitles?> _loading = FutureCoalescer();
  LibraryTitles? _titles;
  DateTime? _loadedAt;

  /// What the server held when last asked; null when it never answered.
  Future<LibraryTitles?> load({bool again = false}) {
    final loadedAt = _loadedAt;
    if (!again && loadedAt != null && DateTime.now().difference(loadedAt) < _goodFor) return Future.value(_titles);
    return _loading.run(() async {
      try {
        final server = _server();
        if (server != null) {
          _titles = LibraryTitles(await server.fetchLibraryTitles());
          _loadedAt = DateTime.now();
        }
      } catch (error, stackTrace) {
        appLogger.w('Titles on the server could not be listed', error: error, stackTrace: stackTrace);
      }
      return _titles;
    });
  }

  Future<List<MediaItem>> items(List<String> ids) async =>
      ids.isEmpty ? const [] : await _server()?.fetchTitlesById(ids) ?? const [];
}

/// Everything on the server, to tell which wanted titles are already there.
///
/// A list of hundreds is matched against one answer of the server instead of
/// asking it about every title.
class LibraryTitles {
  LibraryTitles(Iterable<LibraryTitle> titles) {
    for (final title in titles) {
      if (title.kind == MediaKind.show) shows.add(title);
      if (title.saga case final saga?) {
        _sagas[title.id] = saga;
        (_bySaga[saga] ??= []).add(title);
      }
      for (final key in title.ids.allKeys) {
        _byId.putIfAbsent('${title.kind.id}/$key', () => title);
      }
      for (final name in {for (final name in title.names) foldTitle(name)}) {
        if (name.isNotEmpty) (_byName['${title.kind.id}/$name'] ??= []).add(title);
      }
    }
  }

  final List<LibraryTitle> shows = [];
  final Map<String, LibraryTitle> _byId = {};
  final Map<String, List<LibraryTitle>> _byName = {};
  final Map<String, String> _sagas = {};
  final Map<String, List<LibraryTitle>> _bySaga = {};

  /// The films that tell one story with the film [id], itself included; none
  /// when it stands alone.
  List<LibraryTitle> sagaOf(String id) => _bySaga[_sagas[id]] ?? const [];

  LibraryTitle? find(WatchlistEntry entry) {
    for (final key in entry.idKeys) {
      if (_byId[key] case final found?) return found;
    }
    final byName = _named(entry, entry.title, entry.year);
    if (byName != null || !entry.anime || entry.kind != MediaKind.show) return byName;
    // A later season is a title of its own on anime sites, with its own year.
    final series = stripSeasonSuffix(entry.title);
    return series == null ? null : _named(entry, series, null);
  }

  LibraryTitle? _named(WatchlistEntry entry, String name, int? year) {
    final external = entry.ids.toExternalIds();
    for (final title in _byName['${entry.kind.id}/${foldTitle(name)}'] ?? const <LibraryTitle>[]) {
      final sameYear = year == null || title.year == null || (year - title.year!).abs() <= 1;
      if (sameYear && !contradicts(external, title.ids.toExternalIds())) return title;
    }
    return null;
  }
}

/// The ids a Jellyfin item carries, those of the anime plugins included.
CatalogItemIds libraryIdsOf(Map<String, Object?> providerIds) {
  int? anime(List<String> names) {
    for (final MapEntry(:key, :value) in providerIds.entries) {
      if (names.contains(key.toLowerCase()) && value is String) return int.tryParse(value);
    }
    return null;
  }

  return CatalogItemIds.fromExternal(
    ExternalIds.fromJellyfinProviderIds(providerIds),
  ).mergedWith(CatalogItemIds(mal: anime(const ['myanimelist', 'mal']), anilist: anime(const ['anilist'])));
}

/// The series of films a Jellyfin item belongs to, by its number at TMDB.
String? librarySagaOf(Map<String, Object?> providerIds) {
  for (final MapEntry(:key, :value) in providerIds.entries) {
    if (key.toLowerCase() == 'tmdbcollection' && value is String && value.isNotEmpty) return value;
  }
  return null;
}
