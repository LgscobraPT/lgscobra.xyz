import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plezy/calendar/airing.dart';
import 'package:plezy/calendar/release_calendar.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/catalog/catalog_item.dart';
import 'package:plezy/models/trackers/fribb_mapping_row.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/watchlist/library_titles.dart';
import 'package:plezy/watchlist/watchlist.dart';
import 'package:plezy/watchlist/watchlist_entry.dart';

import '../test_helpers/io_fakes.dart';
import '../test_helpers/prefs.dart';
import 'calendar_fakes.dart';

WatchlistEntry wanted(String title, {int? anilist, int? mal, int? tvdb, MediaKind kind = MediaKind.show}) =>
    WatchlistEntry(
      kind: kind,
      title: title,
      ids: CatalogItemIds(anilist: anilist, mal: mal, tvdb: tvdb),
      anime: true,
    );

void main() {
  final monday = DateTime.utc(2026, 12, 28);
  final nextMonday = DateTime.utc(2027, 1, 4);
  // Friday at three in the afternoon in Japan.
  final now = japan(2027, 1, 1, 15);

  late Directory folder;
  late Watchlist list;
  late FakeAiring source;
  late FakeMappings mappings;
  late FakeServer server;

  setUp(() async {
    resetSharedPreferencesForTest();
    folder = await Directory.systemTemp.createTemp('calendar');
    PathProviderPlatform.instance = FakePathProvider(folder);
    await SettingsService.getInstance();
    list = Watchlist(profileId: 'p', prefs: (await StorageService.getInstance()).prefs, store: () => null);
    source = FakeAiring();
    mappings = FakeMappings();
    server = FakeServer();
  });

  // The page does not wait for what it knows to be written down.
  Future<void> written() => Future<void>.delayed(const Duration(milliseconds: 80));

  tearDown(() async {
    await written();
    list.dispose();
    await folder.delete(recursive: true);
  });

  ReleaseCalendar open({DateTime? at}) {
    final calendar = ReleaseCalendar(
      profileId: 'p',
      list: list,
      titles: ServerTitles(() => server),
      server: () => server,
      source: source,
      mappings: mappings,
      now: () => at ?? now,
    );
    addTearDown(calendar.dispose);
    return calendar;
  }

  List<String> week(ReleaseCalendar calendar, [CalendarScope scope = CalendarScope.mine]) => [
    for (final airing in calendar.between(scope, monday, nextMonday, CalendarClock.japan))
      '${airing.anime.title} ${airing.numbers.join(',')} on ${airing.day.day}',
  ];

  test('shows the anime of the watchlist and no other', () async {
    source
      ..add(1, 'Mine', shown: {4: japan(2027, 1, 2, 18), 5: japan(2027, 1, 9, 18)})
      ..add(2, 'Not mine', shown: {1: japan(2027, 1, 2, 19)});
    list.addAll([wanted('Mine', anilist: 1)]);
    final calendar = open();
    expect(calendar.isReady, isFalse);

    await calendar.show(CalendarScope.mine, monday, nextMonday);
    expect(week(calendar), ['Mine 4 on 2']);
    expect(calendar.hasDays(CalendarScope.mine, monday, nextMonday), isTrue);
    expect(calendar.next(CalendarClock.japan)!.numbers, [4]);

    await calendar.show(CalendarScope.everything, monday, nextMonday);
    expect(week(calendar, CalendarScope.everything), ['Mine 4 on 2', 'Not mine 1 on 2']);
  });

  test('a new season is found from an old one, however many lie between', () async {
    source
      ..add(1, 'Season 1', state: AnimeState.over, sequels: [2])
      ..add(2, 'Season 2', state: AnimeState.over, sequels: [3])
      ..add(3, 'Season 3', shown: {1: japan(2027, 1, 3, 23, 30)});
    list.addAll([wanted('Season 1', anilist: 1)]);
    final calendar = open();
    await calendar.show(CalendarScope.mine, monday, nextMonday);
    expect(week(calendar), ['Season 3 1 on 3']);
    expect(calendar.follows(source.anime[3]!), isTrue);
  });

  test('titles are recognised by their number at a database, at MyAnimeList, and by name', () async {
    source
      ..add(1, 'By database', shown: {1: japan(2026, 12, 29, 1)})
      ..add(2, 'By MyAnimeList', mal: 77, shown: {1: japan(2026, 12, 30, 1)})
      ..add(3, 'By name', shown: {1: japan(2026, 12, 31, 1)});
    mappings.rows.add(const FribbMappingRow(anilistId: 1, tvdbId: 500, type: 'TV'));
    list.addAll([
      wanted('Another name for it', tvdb: 500),
      wanted('In Japanese', mal: 77),
      wanted('By name'),
      wanted('Nobody knows it'),
    ]);
    final calendar = open();
    await calendar.show(CalendarScope.mine, monday, nextMonday);
    expect(week(calendar), ['By database 1 on 29', 'By MyAnimeList 1 on 30', 'By name 1 on 31']);

    // What is known by now is not asked again.
    source.asked.clear();
    await calendar.show(CalendarScope.mine, monday, nextMonday);
    expect(source.asked, isEmpty);
  });

  test('following puts an anime on the watchlist and the page, leaving takes it off both', () async {
    final anime = source.add(1, 'New one', shown: {1: japan(2027, 1, 2, 18)});
    final calendar = open();
    await calendar.show(CalendarScope.mine, monday, nextMonday);
    expect(calendar.followsNothing, isTrue);
    await calendar.show(CalendarScope.everything, monday, nextMonday);

    calendar.setFollowed(anime, followed: true);
    expect(list.entries.single.title, 'New one');
    expect(calendar.follows(anime), isTrue);
    await calendar.show(CalendarScope.mine, monday, nextMonday);
    expect(week(calendar), ['New one 1 on 2']);

    calendar.setFollowed(anime, followed: false);
    expect(list.entries, isEmpty);
    expect(week(calendar), isEmpty);
  });

  test('an anime added while the others are looked for is not forgotten', () async {
    source
      ..add(1, 'First', shown: {1: japan(2027, 1, 2, 18)})
      ..add(2, 'Second', shown: {1: japan(2027, 1, 2, 19)});
    list.addAll([wanted('First', anilist: 1)]);
    source.meanwhile = () => list.addAll([wanted('Second', anilist: 2)]);
    final calendar = open();
    await calendar.show(CalendarScope.mine, monday, nextMonday);
    await calendar.show(CalendarScope.mine, monday, nextMonday);
    expect(week(calendar), ['First 1 on 2', 'Second 1 on 2']);
  });

  test('an episode is on the server when one with its date is', () async {
    final shown = {1: japan(2026, 12, 29, 0, 30), 2: japan(2027, 1, 1, 9), 3: japan(2027, 1, 2, 9)};
    source.add(1, 'Night show', shown: shown);
    // After midnight is the evening before to some databases.
    server.has('Night show', episodes: [DateTime.utc(2026, 12, 28), null]);
    list.addAll([wanted('Night show', anilist: 1)]);
    final calendar = open();
    await calendar.show(CalendarScope.mine, monday, nextMonday);
    expect(
      [
        for (final airing in calendar.between(CalendarScope.mine, monday, nextMonday, CalendarClock.japan))
          calendar.episodeOnServer(airing),
      ],
      ['Night show 1', null, null],
    );
  });

  test('suggests what airs and is on the server, but not what is followed already', () async {
    source
      ..add(1, 'Here', shown: {3: japan(2027, 1, 2, 9), 4: japan(2027, 1, 3, 9)})
      ..add(2, 'Elsewhere', shown: {3: japan(2027, 1, 2, 9)})
      ..add(3, 'Followed', shown: {3: japan(2027, 1, 2, 9)});
    server
      ..has('Here')
      ..has('Followed');
    list.addAll([wanted('Followed', anilist: 3)]);
    final calendar = open();
    await calendar.show(CalendarScope.mine, monday, nextMonday);
    await calendar.suggest(monday, nextMonday);
    expect([for (final airing in calendar.onServerToo(monday, nextMonday, CalendarClock.japan)) airing.key], ['1/3']);
  });

  test('what comes later is told apart from what is over, the soonest first', () async {
    source
      ..add(1, 'Only a year', state: AnimeState.upcoming, start: const RoughDate(2027))
      ..add(2, 'In April', state: AnimeState.upcoming, start: const RoughDate(2027, 4))
      ..add(3, 'On a break', next: (number: 9, at: japan(2027, 2, 1, 18)))
      ..add(4, 'Over', state: AnimeState.over)
      ..add(5, 'No date', state: AnimeState.upcoming)
      ..add(6, 'This week', next: (number: 2, at: japan(2027, 1, 2, 18)));
    list.addAll([for (final anime in source.anime.values) wanted(anime.title, anilist: anime.id)]);
    final calendar = open();
    await calendar.show(CalendarScope.mine, monday, nextMonday);
    expect(
      [for (final anime in calendar.comingAfter(startInJapan(nextMonday))) anime.title],
      ['On a break', 'In April', 'Only a year', 'No date'],
    );
  });

  test('the last answer is there without a connection, and a new one is asked for when it is back', () async {
    source.add(1, 'Mine', shown: {4: japan(2027, 1, 2, 18)});
    list.addAll([wanted('Mine', anilist: 1)]);
    await open().show(CalendarScope.mine, monday, nextMonday);
    await written();

    source.offline = true;
    final calendar = open(at: now.add(const Duration(hours: 12)));
    await calendar.show(CalendarScope.mine, monday, nextMonday);
    expect(calendar.failed, isTrue);
    expect(week(calendar), ['Mine 4 on 2']);

    source
      ..offline = false
      ..episodes.clear()
      ..add(1, 'Mine', shown: {4: japan(2027, 1, 3, 18)});
    await calendar.show(CalendarScope.mine, monday, nextMonday, again: true);
    expect(calendar.failed, isFalse);
    // Put off by a day, it is not on the old one as well.
    expect(week(calendar), ['Mine 4 on 3']);

    await written();
    await ReleaseCalendar.forgetAll();
    expect(folder.listSync(recursive: true).where((file) => file.path.contains('release-calendar')), isEmpty);
  });
}
