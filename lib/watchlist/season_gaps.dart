import 'dart:math' as math;

import '../alerts/episode_numbers.dart';
import '../media/title_copies.dart';

/// What the request page says about a season.
enum SeasonClaim { none, asked, failed, partly, onServer }

/// A season as the catalogue lists it.
class SeasonListing {
  const SeasonListing({
    required this.number,
    required this.episodes,
    this.airDate,
    this.posterUrl,
    this.claim = SeasonClaim.none,
  });

  final int number;

  /// All of them, those still to come included.
  final int episodes;
  final DateTime? airDate;
  final String? posterUrl;
  final SeasonClaim claim;

  SeasonListing claimed(SeasonClaim claim) =>
      SeasonListing(number: number, episodes: episodes, airDate: airDate, posterUrl: posterUrl, claim: claim);

  /// A list, because a long series has dozens of them.
  List<Object?> toJson() => [number, episodes, claim.name, airDate?.millisecondsSinceEpoch, posterUrl];

  static SeasonListing? fromJson(Object? json) => switch (json) {
    [final int number, final int episodes, final String claim, final int? airDate, final String? posterUrl] =>
      SeasonListing(
        number: number,
        episodes: episodes,
        airDate: airDate == null ? null : DateTime.fromMillisecondsSinceEpoch(airDate),
        posterUrl: posterUrl,
        claim: SeasonClaim.values.asNameMap()[claim] ?? SeasonClaim.none,
      ),
    _ => null,
  };
}

/// Every season there is of a series, whatever the server holds of it.
class SeriesListing {
  const SeriesListing({
    required this.seasons,
    this.isOver = false,
    this.isBlocked = false,
    this.latest,
    this.posterUrl,
    this.backdropUrl,
  });

  final List<SeasonListing> seasons;

  /// Nothing more will come of it.
  final bool isOver;

  /// Nobody may ask for it.
  final bool isBlocked;

  /// The last episode that is out.
  final ({int season, int episode})? latest;
  final String? posterUrl;
  final String? backdropUrl;

  /// With [numbers] asked for since it was read.
  SeriesListing asked(Iterable<int> numbers) => SeriesListing(
    seasons: [
      for (final season in seasons) numbers.contains(season.number) ? season.claimed(SeasonClaim.asked) : season,
    ],
    isOver: isOver,
    isBlocked: isBlocked,
    latest: latest,
    posterUrl: posterUrl,
    backdropUrl: backdropUrl,
  );

  Map<String, Object?> toJson() => {
    'seasons': [for (final season in seasons) season.toJson()],
    if (isOver) 'over': true,
    if (isBlocked) 'blocked': true,
    if (latest case final latest?) 'latest': [latest.season, latest.episode],
    'poster': ?posterUrl,
    'backdrop': ?backdropUrl,
  };

  static SeriesListing? fromJson(Object? json) => switch (json) {
    {'seasons': final List<Object?> seasons} => SeriesListing(
      seasons: [for (final season in seasons) ?SeasonListing.fromJson(season)],
      isOver: json['over'] == true,
      isBlocked: json['blocked'] == true,
      latest: switch (json['latest']) {
        [final int season, final int episode] => (season: season, episode: episode),
        _ => null,
      },
      posterUrl: json['poster'] as String?,
      backdropUrl: json['backdrop'] as String?,
    ),
    _ => null,
  };
}

/// A server that can say which episodes it holds, series by series, in one go.
abstract interface class OwnedEpisodesSource {
  Future<Map<String, OwnedEpisodes>> fetchOwnedEpisodes();
}

/// The episodes of one series on the server.
class OwnedEpisodes {
  /// By season. An episode without a number goes by its id.
  final Map<int, Set<Object>> _seasons = {};

  void add(ServerEpisode episode) {
    final season = _seasons[episode.season ?? 1] ??= {};
    episode.number == null ? season.add(episode.id) : season.addAll(episode.numbers);
  }

  /// How many episodes there are of each season, the specials left out.
  ///
  /// The same series can be on the server more than once. Under one name, in
  /// two libraries, the copies hold the same episodes. Under several, as anime
  /// is often kept, each is a season of its own that calls itself the first,
  /// and what they hold adds up.
  static Map<int, int> count(Iterable<({String name, OwnedEpisodes episodes})> copies) {
    final byName = <String, Map<int, Set<Object>>>{};
    for (final (:name, :episodes) in copies) {
      final seasons = byName[foldTitle(name)] ??= {};
      for (final MapEntry(key: season, value: numbers) in episodes._seasons.entries) {
        if (season > 0) (seasons[season] ??= {}).addAll(numbers);
      }
    }
    final counts = <int, int>{};
    for (final MapEntry(key: season, value: numbers) in byName.values.expand<MapEntry<int, Set<Object>>>(
      (seasons) => seasons.entries,
    )) {
      counts[season] = (counts[season] ?? 0) + numbers.length;
    }
    return counts;
  }
}

/// Where a season stands between being made and being on the server.
enum SeasonStanding { onServer, partly, missing, asked, failed, coming }

/// A season with its place on the shelf.
class ShelfSeason {
  const ShelfSeason(this.listing, this.standing, {required this.have, required this.out});

  final SeasonListing listing;
  final SeasonStanding standing;

  /// Episodes on the server, and those that are out.
  final int have;
  final int out;

  int get number => listing.number;
}

/// Lays what the server holds of a series beside everything there is of it.
///
/// Some libraries number the episodes of a series right through, or put them
/// into fewer seasons than the catalogue does. Episodes beyond what a season
/// has are taken for those of the next ones that seem to be missing.
List<ShelfSeason> shelve(SeriesListing listing, Map<int, int> owned, {required DateTime now}) {
  final seasons = [
    for (final season in listing.seasons)
      if (season.number > 0 && season.episodes > 0) season,
  ]..sort((a, b) => a.number.compareTo(b.number));
  final sizes = {for (final season in seasons) season.number: season.episodes};
  var spare = 0;
  for (final MapEntry(key: season, value: count) in owned.entries) {
    spare += math.max(0, count - (sizes[season] ?? 0));
  }
  final dated = seasons.any((season) => season.airDate != null);
  return [
    for (final season in seasons)
      () {
        final out = _out(listing, season, now, dated: dated);
        var have = owned[season.number] ?? 0;
        if (have == 0 && out > 0) {
          // The catalogue may count an episode or two more than there are.
          if (spare >= out * 0.8) have = math.min(spare, out);
          spare -= have;
          // What does not fill this season says nothing about later ones.
          if (have == 0) spare = 0;
        }
        final standing = switch (season.claim) {
          _ when have > 0 => have >= out ? SeasonStanding.onServer : SeasonStanding.partly,
          SeasonClaim.onServer => SeasonStanding.onServer,
          SeasonClaim.partly => SeasonStanding.partly,
          SeasonClaim.asked => SeasonStanding.asked,
          _ when out == 0 => SeasonStanding.coming,
          SeasonClaim.failed => SeasonStanding.failed,
          SeasonClaim.none => SeasonStanding.missing,
        };
        return ShelfSeason(season, standing, have: have, out: out);
      }(),
  ];
}

/// How many episodes of [season] are out.
int _out(SeriesListing listing, SeasonListing season, DateTime now, {required bool dated}) {
  final airDate = season.airDate;
  if (airDate == null) return !dated || listing.isOver ? season.episodes : 0;
  if (airDate.isAfter(now)) return 0;
  final latest = listing.latest;
  return latest == null || latest.season != season.number || listing.isOver
      ? season.episodes
      : math.min(season.episodes, math.max(1, latest.episode));
}

/// Numbers in order as runs, such as 3 to 5 and 8.
List<(int, int)> runsOf(Iterable<int> numbers) {
  final runs = <(int, int)>[];
  for (final number in numbers.toSet().toList()..sort()) {
    final last = runs.lastOrNull;
    if (last != null && last.$2 == number - 1) {
      runs.last = (last.$1, number);
    } else {
      runs.add((number, number));
    }
  }
  return runs;
}
