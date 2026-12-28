import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/episode_collection.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_server_client.dart';

import '../test_helpers/media_items.dart';

class _Client implements MediaServerClient {
  _Client({this.onDeck, this.episodes = const []});

  final MediaItem? onDeck;
  final List<MediaItem> episodes;

  @override
  Future<({MediaItem? item, MediaItem? onDeckEpisode})> fetchItemWithOnDeck(
    String id, {
    void Function(MediaItem item)? onItemReady,
  }) async => (item: null, onDeckEpisode: onDeck);

  @override
  Future<List<MediaItem>> fetchPlayableDescendants(String parentId) async => episodes;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MediaItem _episode(String id, int season, int number) =>
    testMediaItem(id: id, kind: MediaKind.episode, parentIndex: season, index: number);

void main() {
  final show = testMediaItem(id: 'show', kind: MediaKind.show, serverId: 'home');

  test('Play on a series goes on where the viewer is', () async {
    final client = _Client(onDeck: _episode('s2e3', 2, 3), episodes: [_episode('s1e1', 1, 1)]);
    final episode = await episodeToPlayOf(client, show);
    expect(episode?.id, 's2e3');
    expect(episode?.serverId, 'home', reason: 'the player needs to know the server');
  });

  test('a series seen to the end, or never begun, starts at its first episode, not at a special', () async {
    final client = _Client(episodes: [_episode('s0e1', 0, 1), _episode('s1e2', 1, 2), _episode('s1e1', 1, 1)]);
    expect((await episodeToPlayOf(client, show))?.id, 's1e1');
  });

  test('a series without episodes has nothing to play', () async {
    expect(await episodeToPlayOf(_Client(), show), isNull);
  });
}
