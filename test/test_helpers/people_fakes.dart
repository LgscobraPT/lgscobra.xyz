import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/people/people.dart';
import 'package:plezy/people/people_board.dart';
import 'package:plezy/people/people_source.dart';

/// People and their titles, in memory.
class FakePeopleSource implements PeopleSource {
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
