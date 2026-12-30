import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/profiles/viewer_history.dart';
import 'package:plezy/services/base_shared_preferences_service.dart';

import '../test_helpers/prefs.dart';
import '../test_helpers/viewer_store.dart';

void main() {
  setUp(() async {
    resetSharedPreferencesForTest();
    ViewerHistory.debugReset();
    ViewerHistory.attach(await BaseSharedPreferencesService.sharedCache());
  });
  tearDown(ViewerHistory.debugReset);

  const hour = Duration(hours: 1);
  Map<String, dynamic> movie(String id) => {
    'Id': id,
    'Type': 'Movie',
    'UserData': {'Played': true, 'PlaybackPositionTicks': 5, 'IsFavorite': true},
  };
  Map<String, dynamic> episode(String id, {String series = 'show'}) => {
    'Id': id,
    'Type': 'Episode',
    'SeriesId': series,
    'SeasonId': 'season',
  };

  test('only viewer profiles keep a history of their own', () {
    ViewerHistory.select('local-main');
    expect(ViewerHistory.active, isNull);
    expect(ViewerHistory.overlay(movie('m')), movie('m'));

    ViewerHistory.select(ViewerHistory.newProfileId('a'));
    expect(ViewerHistory.active?.profileId, 'viewer-a');
  });

  test('replaces the watch state of the account and keeps its favourites', () {
    ViewerHistory.select('viewer-a');
    expect(ViewerHistory.overlay(movie('m'))['UserData'], {
      'Played': false,
      'PlayCount': 0,
      'PlaybackPositionTicks': 0,
      'IsFavorite': true,
    });

    ViewerHistory.active!.report('m', position: hour * 0.5, duration: hour);
    expect(ViewerHistory.overlay(movie('m'))['UserData'], containsPair('PlaybackPositionTicks', 18000000000));
  });

  test('counts a title as started after 5% and finished after 90%', () {
    ViewerHistory.select('viewer-a');
    final history = ViewerHistory.active!;
    history.report('m', position: hour * 0.04, duration: hour);
    expect(history['m'], isNull);
    history.report('m', position: hour * 0.4, duration: hour);
    expect(history.resumable, ['m']);
    history.report('m', position: hour * 0.92, duration: hour);
    expect(history.resumable, isEmpty);
    expect(history['m']!.played, isTrue);
    // Watching it again does not undo that it was seen.
    history.report('m', position: hour * 0.2, duration: hour);
    expect(history['m']!.played, isTrue);
    expect(history.resumable, ['m']);
  });

  test('a finished title opened by mistake stays as it was', () async {
    ViewerHistory.select('viewer-a');
    final history = ViewerHistory.active!..mark('m', played: true);
    final before = history['m']!;
    await Future<void>.delayed(const Duration(milliseconds: 2));
    history.report('m', position: hour * 0.02, duration: hour);
    expect(history['m'], same(before));
  });

  test('a series leaves the up-next list while one of its episodes is under way', () async {
    ViewerHistory.select('viewer-a');
    final history = ViewerHistory.active!;
    for (final id in ['e1', 'e2']) {
      ViewerHistory.overlay(episode(id));
    }
    history.report('e1', position: hour, duration: hour);
    expect(history.startedSeries.single.episodeId, 'e1');
    await Future<void>.delayed(const Duration(milliseconds: 2));
    history.report('e2', position: hour * 0.5, duration: hour);
    expect(history.startedSeries, isEmpty);
    expect(history.resumableIn('show'), 'e2');
  });

  test('counts what is left of a series', () {
    ViewerHistory.select('viewer-a');
    final show = {'Id': 'show', 'Type': 'Series', 'RecursiveItemCount': 2};
    ViewerHistory.active!.mark('e1', played: true, seriesId: 'show', seasonId: 'season');
    expect(ViewerHistory.overlay(show)['UserData'], containsPair('UnplayedItemCount', 1));
    ViewerHistory.active!.mark('e2', played: true, seriesId: 'show', seasonId: 'season');
    expect(ViewerHistory.overlay(show)['UserData'], containsPair('Played', true));
  });

  test('two devices end up with the newest of each title', () async {
    final server = MemoryViewerStore();
    ViewerHistory.select('viewer-a');
    await ViewerHistory.active!.pull(server);
    ViewerHistory.active!
      ..mark('seen-on-both', played: true)
      ..mark('seen-here', played: true);
    await ViewerHistory.active!.flush();

    // The other device starts empty.
    ViewerHistory.debugReset();
    await Future<void>.delayed(const Duration(milliseconds: 2));
    ViewerHistory.select('viewer-a');
    final other = ViewerHistory.active!;
    other.mark('seen-on-both', played: false);
    await other.pull(server);
    expect(other['seen-here']!.played, isTrue);
    expect(other['seen-on-both']!.played, isFalse);
    await other.flush();
    expect(server.rows['history-viewer-a']!['history'], contains('seen-here'));
  });

  test('survives a restart and stays out of the way when the server is gone', () async {
    ViewerHistory.select('viewer-a');
    await ViewerHistory.active!.pull(MemoryViewerStore(broken: true));
    ViewerHistory.active!.mark('m', played: true);
    await ViewerHistory.active!.flush();

    ViewerHistory.select(null);
    ViewerHistory.select('viewer-a');
    expect(ViewerHistory.active!['m']!.played, isTrue);

    // What was watched meanwhile reaches the server when it is back.
    final server = MemoryViewerStore();
    await ViewerHistory.active!.pull(server);
    await ViewerHistory.active!.flush();
    expect(server.rows['history-viewer-a']!['history'], contains('"m"'));
  });

  test('forgets a deleted profile', () async {
    ViewerHistory.select('viewer-a');
    ViewerHistory.active!.mark('m', played: true);
    await ViewerHistory.active!.flush();
    await ViewerHistory.forget('viewer-a');
    ViewerHistory.select('viewer-a');
    expect(ViewerHistory.active!['m'], isNull);
  });

  test('counts each time a title is watched to the end once', () {
    ViewerHistory.select('viewer-a');
    final history = ViewerHistory.active!;
    void watchToTheEnd() {
      for (final fraction in [0.1, 0.5, 0.92, 0.95, 1.0]) {
        history.report('m', position: hour * fraction, duration: hour);
      }
    }

    watchToTheEnd();
    expect(history['m']!.plays, 1);
    watchToTheEnd();
    expect(history['m']!.plays, 2);
    expect(WatchEntry.fromJson(history['m']!.toJson())!.plays, 2);
    expect(WatchEntry.fromJson([0, 1, 5, null, null])!.plays, 1);
    history.mark('m', played: false);
    expect(history['m']!.plays, 0);
  });
}
