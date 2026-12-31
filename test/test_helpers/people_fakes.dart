import 'dart:convert';
import 'dart:typed_data';

import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/people/people.dart';
import 'package:plezy/people/people_board.dart';
import 'package:plezy/people/people_source.dart';
import 'package:plezy/people/scenes.dart';

/// People and their titles, in memory.
class FakePeopleSource extends FakeScenes implements PeopleSource {
  /// Null for a server without the add-on.
  List<Person>? people = const [];
  PersonProfile? profile;
  bool broken = false;

  /// Of the add-on.
  @override
  String? peopleVersion = PeopleBoard.addOnVersion;
  int asked = 0;
  final List<Set<String>> titlesAsked = [];

  final Map<String, MediaItem> titles = {
    for (final title in [
      MediaItem.jellyfin(
        id: 'e1',
        kind: MediaKind.episode,
        serverId: 'srv-1',
        title: 'Chapter 1',
        grandparentId: 's1',
        grandparentTitle: 'Harbour Lights',
        parentIndex: 1,
        index: 6,
      ),
      MediaItem.jellyfin(id: 's1', kind: MediaKind.show, serverId: 'srv-1', title: 'Harbour Lights'),
      MediaItem.jellyfin(id: 'f1', kind: MediaKind.movie, serverId: 'srv-1', title: 'Film'),
      for (var i = 0; i < 3; i++)
        MediaItem.jellyfin(id: 'g$i', kind: MediaKind.movie, serverId: 'srv-1', title: 'Film with a name $i'),
    ])
      title.id: title,
  };

  @override
  Future<List<Person>?> fetchPeople() async {
    asked++;
    if (broken) throw StateError('unreachable');
    return people;
  }

  @override
  Future<PersonProfile?> fetchPersonProfile(String id) async {
    if (broken) throw StateError('unreachable');
    return profile;
  }

  @override
  Future<Map<String, MediaItem>> fetchTitles(List<String> ids) async {
    titlesAsked.add(ids.toSet());
    return {for (final id in ids) id: ?titles[id]};
  }
}

/// A server that cuts scenes, or fails to.
class FakeScenes implements SceneSource {
  /// How each piece stands, by its kind; the others are ready.
  final Map<String, SceneState> states = {};
  final List<String> piecesAsked = [];

  @override
  Future<SceneState> sceneState(String itemId, String piece) async {
    piecesAsked.add('$itemId/$piece');
    return states[piece.split('-').first] ?? SceneState.ready;
  }

  @override
  String scenePicture(String itemId, String piece) => 'https://films.test/$itemId/$piece';

  /// What is at such an address.
  static Future<Uint8List> load(String url) async => base64Decode(switch (url.split('/').last.split('-').first) {
    'overview' || 'near' => _sheet,
    'still' => _still,
    _ => _reel,
  });

  /// 16 by 9, black.
  static const _still = 'UklGRh4AAABXRUJQVlA4TBEAAAAvDwACAAdQhSpUof+BiOh/AAA=';

  /// Red, green and blue for 100 ms each.
  static const _reel =
      'UklGRroAAABXRUJQVlA4WAoAAAACAAAADwAACAAAQU5JTQYAAAAAAAAAAABBTk1GKgAAAAAAAAAAAA8AAAgAAGQAAAJWUDhMEQAAAC8PAAIAB1CU'
      'Ihel/4GI6H8AAEFOTUYqAAAAAAAAAAAADwAACAAAZAAAAFZQOEwRAAAALw8AAgAHUOSiFKX/gYjofwAAQU5NRioAAAAAAAAAAAAPAAAIAABkAAAA'
      'VlA4TBEAAAAvDwACAAdQlKIUuf+BiOh/AAA=';

  /// Six by four pictures: number 13 in colour, 20 white, the others black.
  static const _sheet =
      'UklGRkgAAABXRUJQVlA4TDwAAAAvX8AIAB8gJCCSxyb65YaQgEju+L/HEUICIjlhruPmP/4AU8ZgKpINJZVUUoQ3/lZE/yegT3Z+PxMoZAE=';
}
