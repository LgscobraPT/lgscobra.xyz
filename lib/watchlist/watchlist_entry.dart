import 'package:flutter/foundation.dart';

import '../media/media_item.dart';
import '../media/media_kind.dart';
import '../media/title_copies.dart';
import '../models/catalog/catalog_item.dart';

/// One title a person wants to watch, on the server or not.
@immutable
class WatchlistEntry {
  const WatchlistEntry({
    required this.kind,
    required this.title,
    this.year,
    this.ids = const CatalogItemIds(),
    this.posterUrl,
    this.anime = false,
    this.addedAt = 0,
    this.at = 0,
    this.removed = false,
  });

  /// [MediaKind.movie] or [MediaKind.show].
  final MediaKind kind;
  final String title;
  final int? year;
  final CatalogItemIds ids;

  /// Where a title that is not on the server gets its picture from.
  final String? posterUrl;
  final bool anime;

  /// Epoch milliseconds: when it was added, and when the entry last changed.
  /// The newer change wins a merge.
  final int addedAt;
  final int at;

  /// Kept for a while after a removal, so that another device which still has
  /// the title does not bring it back.
  final bool removed;

  /// Every id this title answers to.
  Iterable<String> get idKeys => ids.allKeys.map((key) => '${kind.id}/$key');

  /// The title itself, for lists that know nothing else about it.
  String get titleKey => '${kind.id}/${foldTitle(title)}/${year ?? ''}';

  /// This entry with what [other] knows and it does not.
  WatchlistEntry filledFrom(WatchlistEntry other) => copyWith(
    ids: ids.mergedWith(other.ids),
    year: year ?? other.year,
    posterUrl: posterUrl ?? other.posterUrl,
    anime: anime || other.anime,
  );

  WatchlistEntry copyWith({
    String? title,
    int? year,
    CatalogItemIds? ids,
    String? posterUrl,
    bool? anime,
    int? addedAt,
    int? at,
    bool? removed,
  }) => WatchlistEntry(
    kind: kind,
    title: title ?? this.title,
    year: year ?? this.year,
    ids: ids ?? this.ids,
    posterUrl: posterUrl ?? this.posterUrl,
    anime: anime ?? this.anime,
    addedAt: addedAt ?? this.addedAt,
    at: at ?? this.at,
    removed: removed ?? this.removed,
  );

  /// A stand-in for the pages that show titles from outside the library. It
  /// names Seerr as its source when Seerr can tell more about it.
  CatalogItem toCatalogItem() => CatalogItem(
    source: ids.tmdb == null ? CatalogSourceId.own : CatalogSourceId.seerr,
    kind: kind,
    title: title,
    year: year,
    ids: ids,
    posterUrl: posterUrl,
  );

  factory WatchlistEntry.fromCatalogItem(CatalogItem item) => WatchlistEntry(
    kind: item.kind,
    title: item.title,
    year: item.year,
    ids: item.ids,
    posterUrl: item.posterFor(500),
    anime:
        (item.genres?.contains('Anime') ?? false) ||
        (item.tags?.any((tag) => tag.name.toLowerCase() == 'anime') ?? false),
  );

  /// A title of the library, whose picture the server has.
  factory WatchlistEntry.fromLibrary(MediaItem item) => WatchlistEntry(
    kind: item.kind,
    title: item.title ?? '',
    year: item.year,
    anime: item.genres?.contains('Anime') ?? false,
  );

  Map<String, Object?> toJson() => {
    'k': kind.id,
    't': title,
    'y': ?year,
    if (ids.hasAny) 'i': ids.toJson(),
    'p': ?posterUrl,
    if (anime) 'a': 1,
    'd': addedAt,
    'at': at,
    if (removed) 'x': 1,
  };

  static WatchlistEntry? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final title = json['t'];
    final at = json['at'];
    final kind = [MediaKind.movie, MediaKind.show].where((kind) => kind.id == json['k']).firstOrNull;
    if (kind == null || title is! String || at is! int) return null;
    return WatchlistEntry(
      kind: kind,
      title: title,
      year: json['y'] as int?,
      ids: json['i'] is Map<String, dynamic>
          ? CatalogItemIds.fromJson(json['i'] as Map<String, dynamic>)
          : const CatalogItemIds(),
      posterUrl: json['p'] as String?,
      anime: json['a'] == 1,
      addedAt: json['d'] as int? ?? at,
      at: at,
      removed: json['x'] == 1,
    );
  }
}

/// Finds an entry by any id it shares with another, or by its title when one
/// of the two has no id to compare.
class WatchlistLookup<T> {
  final Map<String, T> _byId = {};
  final Map<String, ({T value, bool hasIds})> _byTitle = {};

  void add(WatchlistEntry entry, T value) {
    for (final key in entry.idKeys) {
      _byId[key] = value;
    }
    _byTitle[entry.titleKey] = (value: value, hasIds: entry.ids.hasAny);
  }

  T? find(WatchlistEntry entry) {
    for (final key in entry.idKeys) {
      if (_byId[key] case final found?) return found;
    }
    final named = _byTitle[entry.titleKey];
    return named != null && (!named.hasIds || !entry.ids.hasAny) ? named.value : null;
  }
}
