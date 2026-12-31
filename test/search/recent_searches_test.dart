import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_person.dart';
import 'package:plezy/search/recent_searches.dart';
import 'package:plezy/services/storage_service.dart';

import '../test_helpers/prefs.dart';

void main() {
  setUp(resetSharedPreferencesForTest);

  Future<RecentSearches> open(String profile) async =>
      RecentSearches(profileId: profile, prefs: (await StorageService.getInstance()).prefs);

  test('keeps the latest first, once each, per profile', () async {
    final searches = await open('ana');
    for (var i = 0; i < 15; i++) {
      searches.add(RecentSearch.words('search $i'));
    }
    searches.add(const RecentSearch.words('Search 10'));
    expect(searches.entries, hasLength(12));
    expect(searches.entries.first.text, 'Search 10');
    expect(searches.entries.where((search) => search.key == 'search 10'), hasLength(1));

    expect((await open('ana')).entries.first.text, 'Search 10');
    expect((await open('rui')).entries, isEmpty);

    searches.remove(searches.entries.first);
    expect(searches.entries.first.text, 'search 14');
    searches.clear();
    expect((await open('ana')).entries, isEmpty);
  });

  test('the key of the server is not kept with the picture of a person', () async {
    final searches = await open('ana');
    searches.add(
      RecentSearch.person(
        MediaPerson(
          id: '7',
          name: 'Tom Hanks',
          thumbPath: 'https://server.example/base/Items/7/Images/Primary?tag=abc&api_key=secret',
          backend: MediaBackend.jellyfin,
          serverId: ServerId('home'),
        ),
      ),
    );
    final kept = (await open('ana')).entries.single;
    expect(kept.personId, '7');
    expect(kept.picture, '/Items/7/Images/Primary?tag=abc');
  });
}
