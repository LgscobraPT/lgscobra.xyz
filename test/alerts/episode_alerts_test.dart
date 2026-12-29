import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/alerts/episode_alerts.dart';
import 'package:plezy/alerts/episode_numbers.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/catalog/catalog_item.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/watchlist/library_titles.dart';
import 'package:plezy/watchlist/watchlist_entry.dart';

import '../test_helpers/prefs.dart';

/// A server whose series are lists of episodes.
class _Server implements EpisodeSource {
  final Map<String, List<ServerEpisode>> series = {};
  final List<String> asked = [];
  bool down = false;

  LibraryTitles get library => LibraryTitles([
    for (final id in series.keys) LibraryTitle(id: id, kind: MediaKind.show, names: [id], ids: const CatalogItemIds()),
  ]);

  void put(String name, int season, int number, {String copy = '', int? last}) => (series[name] ??= []).add(
    ServerEpisode(id: '$name-$season-$number$copy', season: season, number: number, lastNumber: last),
  );

  @override
  Future<Map<String, String>> fetchSeriesMarks(List<String> seriesIds) async => {
    for (final id in seriesIds) id: series[id]!.map((episode) => episode.id).join(),
  };

  @override
  Future<List<ServerEpisode>> fetchEpisodesOf(String seriesId) async {
    asked.add(seriesId);
    if (down) throw Exception('no answer');
    return series[seriesId]!;
  }
}

WatchlistEntry _show(String title) => WatchlistEntry(kind: MediaKind.show, title: title);

void main() {
  setUp(resetSharedPreferencesForTest);

  Future<EpisodeAlerts> open() async =>
      EpisodeAlerts(profileId: 'viewer-1', prefs: (await StorageService.getInstance()).prefs);

  test('only what comes after a series is on the list is news', () async {
    final server = _Server()
      ..put('Dark', 1, 1)
      ..put('Dark', 1, 2)
      ..put('Lost', 1, 1);
    final alerts = await open();
    Future<List<EpisodeAlert>> check() =>
        alerts.check(wanted: [_show('Dark')], library: server.library, source: server);

    expect(await check(), isEmpty);
    expect(await check(), isEmpty);
    expect(server.asked, ['Dark'], reason: 'nothing changed, so the episodes are not asked for again');

    server
      ..put('Dark', 1, 3)
      ..put('Lost', 1, 2);
    final found = (await check()).single;
    expect((found.title, found.season, found.number, found.count, found.arrived), ('Dark', 1, 3, 1, false));
    expect(found.text, 'New episode: S1 E3');
    expect(alerts.unseen, 1);
    expect(await check(), isEmpty);

    await alerts.markSeen();
    final reopened = await open();
    expect((reopened.alerts.length, reopened.unseen), (1, 0));
    expect(
      await reopened.check(wanted: [_show('Dark')], library: server.library, source: server),
      isEmpty,
      reason: 'kept on the device',
    );
  });

  test('a better copy of an episode is not news', () async {
    final server = _Server()..put('Dark', 1, 1);
    final alerts = await open();
    await alerts.check(wanted: [_show('Dark')], library: server.library, source: server);
    server.series['Dark']!.clear();
    server.put('Dark', 1, 1, copy: '-1080p');
    expect(await alerts.check(wanted: [_show('Dark')], library: server.library, source: server), isEmpty);
  });

  test('a disk that was gone for a while brings no news', () async {
    final server = _Server()..put('Dark', 1, 1);
    final alerts = await open();
    final wanted = [_show('Dark')];
    await alerts.check(wanted: wanted, library: server.library, source: server);
    expect(await alerts.check(wanted: wanted, library: LibraryTitles(const []), source: server), isEmpty);
    expect(await alerts.check(wanted: wanted, library: server.library, source: server), isEmpty);
  });

  test('a series that was waited for says that it is there', () async {
    final server = _Server();
    final alerts = await open();
    final wanted = [_show('Dark')];
    expect(await alerts.check(wanted: wanted, library: server.library, source: server), isEmpty);
    server.series['Dark'] = [];
    expect(
      await alerts.check(wanted: wanted, library: server.library, source: server),
      isEmpty,
      reason: 'Jellyfin lists a series before its episodes',
    );
    server
      ..put('Dark', 0, 1)
      ..put('Dark', 1, 2)
      ..put('Dark', 1, 1);
    final found = (await alerts.check(wanted: wanted, library: server.library, source: server)).single;
    expect((found.arrived, found.count, found.season, found.number), (true, 3, 1, 1));
  });

  test('a series the server failed on is looked at again', () async {
    final server = _Server()..put('Dark', 1, 1);
    final alerts = await open();
    final wanted = [_show('Dark')];
    await alerts.check(wanted: wanted, library: server.library, source: server);
    server
      ..put('Dark', 1, 2)
      ..down = true;
    await expectLater(alerts.check(wanted: wanted, library: server.library, source: server), throwsException);
    server.down = false;
    expect((await alerts.check(wanted: wanted, library: server.library, source: server)).single.number, 2);
  });

  test('the app takes over what was found while it was closed', () async {
    final server = _Server()..put('Dark', 1, 1);
    final wanted = [_show('Dark')];
    final app = await open();
    await app.check(wanted: wanted, library: server.library, source: server);
    final background = await open();
    server.put('Dark', 1, 2);
    await background.check(wanted: wanted, library: server.library, source: server);

    await app.reload();
    expect(app.unseen, 1);
    expect(await app.check(wanted: wanted, library: server.library, source: server), isEmpty);
  });

  test('episode numbers survive being saved, in runs', () {
    final numbers = EpisodeNumbers.of([
      for (var number = 1; number <= 1100; number++) ServerEpisode(id: '$number', season: 1, number: number),
      const ServerEpisode(id: 'double', season: 2, number: 1, lastNumber: 2),
      const ServerEpisode(id: 'nameless'),
    ]);
    expect(numbers.toJson(), {
      '1': [1, 1100],
      '2': [1, 2],
      'ids': ['nameless'],
    });
    final read = EpisodeNumbers.fromJson(numbers.toJson().cast<String, dynamic>());
    expect(read.contains(const ServerEpisode(id: 'x', season: 2, number: 2)), isTrue);
    expect(read.contains(const ServerEpisode(id: 'x', season: 2, number: 3)), isFalse);
    expect(read.contains(const ServerEpisode(id: 'nameless')), isTrue);
  });

  test('an episode that gets its number later is not new again', () {
    final numbers = EpisodeNumbers.of(const [ServerEpisode(id: 'a', season: 1, number: 1), ServerEpisode(id: 'b')]);
    expect(numbers.contains(const ServerEpisode(id: 'b', season: 1, number: 2)), isTrue);
    expect(numbers.contains(const ServerEpisode(id: 'c', season: 1, number: 3)), isFalse);
  });
}
