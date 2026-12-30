import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/viewing_pace.dart';
import 'package:plezy/profiles/series_paces.dart';
import 'package:plezy/services/storage_service.dart';

import '../test_helpers/prefs.dart';
import '../test_helpers/viewer_store.dart';

void main() {
  setUp(resetSharedPreferencesForTest);

  Future<SeriesPaces> open(MemoryViewerStore? store, {String profileId = 'viewer-1'}) async =>
      SeriesPaces(profileId: profileId, prefs: (await StorageService.getInstance()).prefs, store: () => store);

  final weekend = ViewingPace(episodes: 3, weekdays: const {DateTime.saturday, DateTime.sunday});

  test('a pace is kept on the device', () async {
    final paces = await open(null);
    paces.choose('a', weekend);
    paces.dispose();
    final again = await open(null);
    expect(again['a'], weekend);
    expect(again['b'], isNull);
    expect((await open(null, profileId: 'viewer-2'))['a'], isNull);
  });

  test('a pace follows the profile to another device, and so does taking it back', () async {
    final store = MemoryViewerStore();
    final phone = await open(store);
    phone.choose('a', weekend);
    await phone.sync(force: true);

    resetSharedPreferencesForTest();
    final computer = await open(store);
    expect(computer['a'], isNull);
    var told = 0;
    computer.addListener(() => told++);
    await computer.sync();
    expect(computer['a'], weekend);
    expect(told, 1);

    await Future<void>.delayed(const Duration(milliseconds: 5));
    computer.choose('a', null);
    await computer.sync(force: true);
    await phone.sync(force: true);
    expect(phone['a'], isNull);
  });

  test('nothing is written where nothing changed', () async {
    final store = MemoryViewerStore();
    final paces = await open(store);
    paces.choose('a', weekend);
    await paces.sync(force: true);
    await paces.sync(force: true);
    expect(store.writes, 1);
  });

  test('a choice made out of reach waits for the server', () async {
    final paces = await open(MemoryViewerStore(broken: true));
    paces.choose('a', weekend);
    await paces.sync(force: true);
    expect(paces['a'], weekend);
  });

  test('what cannot be read is no pace', () async {
    final store = MemoryViewerStore()
      ..rows[SeriesPaces.rowIdFor('viewer-1')] = {'paces': '{"a": "x", "b": [1, 2, "99x"], "c": [5]}'};
    final paces = await open(store);
    await paces.sync();
    expect(paces['a'], isNull);
    expect(paces['b'], ViewingPace(episodes: 2));
    expect(paces['c'], isNull);
  });
}
