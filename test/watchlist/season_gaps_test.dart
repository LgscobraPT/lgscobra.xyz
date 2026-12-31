import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/alerts/episode_numbers.dart';
import 'package:plezy/watchlist/season_gaps.dart';

void main() {
  final now = DateTime(2026, 12, 31);

  SeriesListing listing(
    List<int> sizes, {
    Map<int, SeasonClaim> claims = const {},
    Map<int, DateTime?> dates = const {},
    ({int season, int episode})? latest,
    bool isOver = false,
  }) => SeriesListing(
    isOver: isOver,
    latest: latest,
    seasons: [
      const SeasonListing(number: 0, episodes: 7),
      for (final (index, size) in sizes.indexed)
        SeasonListing(
          number: index + 1,
          episodes: size,
          airDate: dates.containsKey(index + 1) ? dates[index + 1] : DateTime(2010 + index),
          claim: claims[index + 1] ?? SeasonClaim.none,
        ),
    ],
  );

  List<SeasonStanding> standings(SeriesListing listing, Map<int, int> owned) => [
    for (final season in shelve(listing, owned, now: now)) season.standing,
  ];

  OwnedEpisodes episodes(Map<int, int> seasons) {
    final owned = OwnedEpisodes();
    for (final MapEntry(key: season, value: count) in seasons.entries) {
      for (var number = 1; number <= count; number++) {
        owned.add(ServerEpisode(id: '$season-$number', season: season, number: number));
      }
    }
    return owned;
  }

  test('a season without an episode is missing, the specials are not', () {
    expect(standings(listing([7, 13, 13]), {1: 7, 3: 13}), [
      SeasonStanding.onServer,
      SeasonStanding.missing,
      SeasonStanding.onServer,
    ]);
  });

  test('a season with some of its episodes is there in part', () {
    final season = shelve(listing([10]), {1: 4}, now: now).single;
    expect(season.standing, SeasonStanding.partly);
    expect((season.have, season.out), (4, 10));
  });

  test('what was asked for, or the request page has, is not missing', () {
    expect(
      standings(
        listing(
          [8, 8, 8, 8, 8],
          claims: {2: SeasonClaim.asked, 3: SeasonClaim.failed, 4: SeasonClaim.onServer, 5: SeasonClaim.partly},
        ),
        {1: 8},
      ),
      [
        SeasonStanding.onServer,
        SeasonStanding.asked,
        SeasonStanding.failed,
        SeasonStanding.onServer,
        SeasonStanding.partly,
      ],
    );
  });

  test('a season that is not out yet is not missing', () {
    expect(standings(listing([8, 8, 8], dates: {2: DateTime(2027, 3), 3: null}), {1: 8}), [
      SeasonStanding.onServer,
      SeasonStanding.coming,
      SeasonStanding.coming,
    ]);
  });

  test('a season that is running is complete with what is out of it', () {
    final running = listing([8, 10], latest: (season: 2, episode: 4));
    expect(standings(running, {1: 8, 2: 4}), everyElement(SeasonStanding.onServer));
    expect(shelve(running, {1: 8}, now: now).last.out, 4);
  });

  test('without any dates every season is taken to be out', () {
    expect(standings(listing([8, 8], dates: {1: null, 2: null}), {1: 8}).last, SeasonStanding.missing);
  });

  test('a series numbered right through has its later seasons', () {
    expect(standings(listing([12, 12, 12]), {1: 36}), everyElement(SeasonStanding.onServer));
    expect(standings(listing([12, 12, 12]), {1: 24}), [
      SeasonStanding.onServer,
      SeasonStanding.onServer,
      SeasonStanding.missing,
    ]);
  });

  test('an episode too many does not stand for a season', () {
    expect(standings(listing([12, 12, 1]), {1: 13}), [
      SeasonStanding.onServer,
      SeasonStanding.missing,
      SeasonStanding.missing,
    ]);
  });

  test('copies of a series are counted once, seasons kept as series are added up', () {
    expect(
      OwnedEpisodes.count([
        (name: 'Dark', episodes: episodes({1: 10})),
        (name: 'Dark', episodes: episodes({1: 10, 2: 8})),
      ]),
      {1: 10, 2: 8},
    );
    expect(
      OwnedEpisodes.count([
        (name: 'Attack on Titan', episodes: episodes({1: 25})),
        (name: 'Attack on Titan Season 2', episodes: episodes({1: 12})),
      ]),
      {1: 37},
    );
  });

  test('counts every episode of a file, and those without a number', () {
    final owned = OwnedEpisodes()
      ..add(const ServerEpisode(id: 'a', season: 2, number: 1, lastNumber: 2))
      ..add(const ServerEpisode(id: 'b', season: 2))
      ..add(const ServerEpisode(id: 'c', season: 0, number: 1));
    expect(OwnedEpisodes.count([(name: 'x', episodes: owned)]), {2: 3});
  });

  test('comes back from the device as it was', () {
    final before = listing(
      [8, 9],
      claims: {2: SeasonClaim.asked},
      dates: {2: null},
      latest: (season: 1, episode: 8),
      isOver: true,
    );
    final after = SeriesListing.fromJson(before.toJson())!;
    expect(after.toJson(), before.toJson());
    expect(after.seasons.last.claim, SeasonClaim.asked);
    expect(after.latest, (season: 1, episode: 8));
    expect(SeriesListing.fromJson('nonsense'), isNull);
  });

  test('numbers in a row are a run', () {
    expect(runsOf([4, 1, 2, 3, 7, 9, 10]), [(1, 4), (7, 7), (9, 10)]);
    expect(runsOf(const []), isEmpty);
  });
}
