import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/calendar/airing.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/catalog/catalog_item.dart';
import 'package:plezy/screens/calendar/anime_scenes.dart';

void main() {
  const here = CalendarAnime(id: 1, title: 'On the server', state: AnimeState.airing);
  const bare = CalendarAnime(id: 2, title: 'There without a picture', state: AnimeState.airing);
  const away = CalendarAnime(id: 3, title: 'Somewhere else', state: AnimeState.airing);
  const unknown = CalendarAnime(id: 4, title: 'Unknown', state: AnimeState.airing);

  late List<Object> asked;
  late AnimeScenes scenes;

  setUp(() {
    asked = [];
    scenes = AnimeScenes(
      idOnServer: (anime) => {1: 'a', 2: 'b'}[anime.id],
      itemsOnServer: (ids) async {
        asked.add(ids);
        return [
          MediaItem(id: 'a', backend: MediaBackend.jellyfin, kind: MediaKind.show, artPath: '/art'),
          MediaItem(id: 'b', backend: MediaBackend.jellyfin, kind: MediaKind.show),
        ];
      },
      clientFor: (_) => null,
      lookUp: (anime) async {
        asked.add(anime.id);
        return anime.id == 4
            ? null
            : CatalogItem(
                source: CatalogSourceId.seerr,
                kind: MediaKind.show,
                title: anime.title,
                ids: const CatalogItemIds(),
                backdropUrl: 'large',
                backdropVariants: const {780: 'small'},
              );
      },
    );
    addTearDown(scenes.dispose);
  });

  test('the server is asked first, and for all at once', () async {
    await scenes.want([here, bare, away, unknown]);
    expect(asked, [
      ['a', 'b'],
      2,
      3,
      4,
    ]);
    expect(scenes.of(here)!.at(1000), '/art');
    expect(scenes.of(bare)!.at(700), 'small');
    expect(scenes.of(away)!.at(1000), 'large');
    expect(scenes.of(unknown), isNull);
  });

  test('nothing is asked twice, not even what was lost', () async {
    await scenes.want([here, unknown]);
    scenes.lost(here);
    asked.clear();
    await scenes.want([here, unknown]);
    expect(asked, isEmpty);
    expect(scenes.of(here), isNull);
  });
}
