import '../media/media_item.dart';
import 'people.dart';

/// Where people and the titles they watch come from.
abstract interface class PeopleSource {
  /// Null when the server has no add-on that tells.
  Future<List<Person>?> fetchPeople();

  /// The add-on's own version, once it has answered.
  String? get peopleVersion;

  /// Null when there is no such person.
  Future<PersonProfile?> fetchPersonProfile(String id);

  Future<Map<String, MediaItem>> fetchTitles(List<String> ids);
}
