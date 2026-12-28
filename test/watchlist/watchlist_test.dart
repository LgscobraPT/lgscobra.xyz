import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/catalog/catalog_item.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/watchlist/watchlist.dart';
import 'package:plezy/watchlist/watchlist_entry.dart';

import '../test_helpers/prefs.dart';
import '../test_helpers/viewer_store.dart';

WatchlistEntry _movie(String title, {int? tmdb, int? year, int at = 0, bool removed = false}) => WatchlistEntry(
  kind: MediaKind.movie,
  title: title,
  year: year,
  ids: CatalogItemIds(tmdb: tmdb),
  addedAt: at,
  at: at,
  removed: removed,
);

void main() {
  setUp(resetSharedPreferencesForTest);

  Future<Watchlist> open(MemoryViewerStore? store, {String profileId = 'viewer-1'}) async {
    final list = Watchlist(profileId: profileId, prefs: (await StorageService.getInstance()).prefs, store: () => store);
    return list;
  }

  Future<void> close(Watchlist list) async {
    await list.sync(force: true);
    list.dispose();
  }

  test('keeps the order of what is added and adds nothing twice', () async {
    final list = await open(null);
    expect(list.addAll([_movie('A', tmdb: 1), _movie('B', tmdb: 2)]), 2);
    expect(list.addAll([_movie('A again', tmdb: 1), _movie('C')]), 1);
    expect(list.entries.map((entry) => entry.title), unorderedEquals(['A', 'B', 'C']));
    expect(list.addAll([_movie('C', tmdb: 3)]), 0, reason: 'the same title, now with an id');
    expect(list.containsIds(MediaKind.movie, const CatalogItemIds(tmdb: 3)), isTrue);
    expect(list.containsIds(MediaKind.show, const CatalogItemIds(tmdb: 3)), isFalse);
    await close(list);
  });

  test('a list follows the profile to another device, removals included', () async {
    final store = MemoryViewerStore();
    final phone = await open(store);
    phone.addAll([_movie('A', tmdb: 1), _movie('B', tmdb: 2)]);
    await phone.sync();

    resetSharedPreferencesForTest();
    final computer = await open(store);
    expect(computer.entries, isEmpty);
    await computer.sync();
    expect(computer.entries.map((entry) => entry.title), ['A', 'B']);

    await Future<void>.delayed(const Duration(milliseconds: 5));
    computer.remove(_movie('A', tmdb: 1));
    await computer.sync();
    await phone.sync(force: true);
    expect(phone.entries.map((entry) => entry.title), ['B']);
    await close(phone);
    await close(computer);
  });

  test('stays on the device while the server cannot be reached', () async {
    final offline = await open(MemoryViewerStore(broken: true));
    offline.addAll([_movie('A', tmdb: 1)]);
    await offline.sync();
    offline.dispose();

    final store = MemoryViewerStore();
    final online = await open(store);
    expect(online.entries.single.title, 'A');
    await online.sync(force: true);
    expect(store.rows.keys, ['watchlist-viewer-1']);
    online.dispose();
  });

  test('profiles do not see each other', () async {
    final store = MemoryViewerStore();
    final one = await open(store);
    final other = await open(store, profileId: 'someone');
    one.addAll([_movie('A', tmdb: 1)]);
    await one.sync();
    await other.sync();
    expect(other.entries, isEmpty);
    await close(one);
    await close(other);
  });

  test('a title can come back after it was removed', () async {
    final list = await open(null);
    list.addAll([_movie('A', tmdb: 1)]);
    list.remove(_movie('A', tmdb: 1));
    expect(list.entries, isEmpty);
    expect(list.addAll([_movie('A', tmdb: 1)]), 1);
    expect(list.entries, hasLength(1));
    await close(list);
  });

  test('the newer change wins and old removals are let go', () {
    final now = DateTime(2026, 12, 28);
    int ago(int days) => now.subtract(Duration(days: days)).millisecondsSinceEpoch;
    final merged = Watchlist.merge(
      [_movie('A', tmdb: 1, at: ago(3)), _movie('B', tmdb: 2, at: ago(1)), _movie('C', at: ago(4))],
      [
        _movie('A', tmdb: 1, at: ago(2), removed: true),
        _movie('B', tmdb: 2, at: ago(2), removed: true),
        _movie('C', tmdb: 3, at: ago(5)),
        _movie('D', tmdb: 4, at: ago(120), removed: true),
      ],
      now: now,
    );
    expect({for (final entry in merged) entry.title: entry.removed}, {'A': true, 'B': false, 'C': false});
    expect(merged.firstWhere((entry) => entry.title == 'C').ids.tmdb, 3);
  });

  test('a season named by an anime site becomes its series once known', () async {
    final list = await open(null);
    const season = WatchlistEntry(
      kind: MediaKind.show,
      title: 'Frieren Season 2',
      year: 2026,
      ids: CatalogItemIds(mal: 59978),
      anime: true,
    );
    list.addAll([season]);
    list.learn({
      season: const CatalogItem(
        source: CatalogSourceId.seerr,
        kind: MediaKind.show,
        title: 'Frieren',
        year: 2023,
        ids: CatalogItemIds(tmdb: 209867),
      ),
    });
    expect(list.entries.single.title, 'Frieren');
    expect(list.entries.single.ids.mal, 59978);
    expect(list.entries.single.ids.tmdb, 209867);
    await close(list);
  });
}
