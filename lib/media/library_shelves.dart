import 'dart:math' as math;

import 'media_hub.dart';
import 'media_kind.dart';

/// A server that can fill a page with rows beyond what is under way or new:
/// what the world is watching, then a row for each genre.
abstract interface class ShelfSource {
  /// Rows over [libraryIds] together. Best effort: empty when the server
  /// cannot answer.
  Future<List<MediaHub>> fetchShelves(List<String> libraryIds, {int maxGenres, int limit});
}

typedef ShelfGenre = ({String id, String name});

/// What choosing rows needs to know about a title.
class ShelfTitle {
  const ShelfTitle({
    required this.id,
    required this.names,
    required this.kind,
    required this.genres,
    this.year,
    this.rating,
    this.released,
  });

  final String id;
  final List<String> names;
  final MediaKind kind;
  final List<ShelfGenre> genres;
  final int? year;
  final double? rating;
  final DateTime? released;
}

/// The titles to feature, best first: those the world is reading about
/// ([readsOf]), then recent and well rated ones.
({List<ShelfTitle> titles, int trending}) pickPopular(
  Iterable<ShelfTitle> titles, {
  required int Function(ShelfTitle title) readsOf,
  required DateTime now,
  int limit = 20,
}) {
  final reads = {for (final title in titles) title: readsOf(title)};
  final trending = [
    for (final MapEntry(key: title, value: count) in reads.entries)
      if (count > 0) title,
  ]..sort((a, b) => reads[b]!.compareTo(reads[a]!));
  // A year of age costs as much as a third of a point: a good film from last
  // year stands above an excellent one from the nineties.
  double freshness(ShelfTitle title) {
    final released = title.released ?? (title.year == null ? null : DateTime(title.year!, 7));
    final age = released == null ? 20.0 : math.max(0, now.difference(released).inDays / 365);
    return math.min(title.rating ?? 5.5, 8.5) - math.min(age, 20) * 0.35;
  }

  final rest = [
    for (final title in titles)
      if (reads[title] == 0) title,
  ]..sort((a, b) => freshness(b).compareTo(freshness(a)));
  return (titles: [...trending, ...rest].take(limit).toList(), trending: math.min(trending.length, limit));
}

/// The biggest genres with what to show in each. A title that already leads
/// one row stands further back in the next, and the order changes from day to
/// day.
List<({ShelfGenre genre, List<ShelfTitle> titles, bool more})> pickGenres(
  List<ShelfTitle> titles, {
  required DateTime now,
  int maxGenres = 12,
  int limit = 20,
  int fewest = 4,
}) {
  final byGenre = <String, List<ShelfTitle>>{};
  final genres = <String, ShelfGenre>{};
  for (final title in titles) {
    for (final genre in title.genres) {
      genres[genre.id] = genre;
      (byGenre[genre.id] ??= []).add(title);
    }
  }
  final ranked = [
    for (final entry in byGenre.entries)
      // One that covers nearly the whole library says nothing about it.
      if (entry.value.length >= fewest && (entry.value.length < titles.length * 0.9 || byGenre.length == 1)) entry,
  ]..sort((a, b) => b.value.length.compareTo(a.value.length));

  final day = now.difference(DateTime(2020)).inDays;
  final shown = <String, int>{};
  double score(ShelfTitle title) {
    // Not Object.hash, which differs from one run of the app to the next.
    final seed = title.id.codeUnits.fold<int>(day, (seed, unit) => (seed * 31 + unit) & 0x3fffffff);
    final jitter = math.Random(seed).nextDouble() * 1.6;
    return (title.rating ?? 5.5) + jitter - (shown[title.id] ?? 0) * 4;
  }

  return [
    for (final MapEntry(key: id, value: members) in ranked.take(maxGenres))
      () {
        final scores = {for (final title in members) title: score(title)};
        final row = (members..sort((a, b) => scores[b]!.compareTo(scores[a]!))).take(limit).toList();
        for (final title in row.take(6)) {
          shown[title.id] = (shown[title.id] ?? 0) + 1;
        }
        return (genre: genres[id]!, titles: row, more: members.length > row.length);
      }(),
  ];
}
