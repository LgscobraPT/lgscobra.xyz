import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../utils/app_logger.dart';
import '../utils/media_server_http_client.dart';
import '../watchlist/list_sites.dart';
import '../watchlist/name_match.dart';

/// A picture offered for a profile.
@immutable
class AvatarChoice {
  const AvatarChoice({required this.name, required this.value, String? preview}) : preview = preview ?? value;

  final String name;

  /// What the profile keeps.
  final String value;

  /// The same picture, no larger than its place among the others needs.
  final String preview;
}

/// Pictures that belong together.
@immutable
class AvatarShelf {
  const AvatarShelf({required this.title, required this.choices});

  final String title;
  final List<AvatarChoice> choices;
}

/// A film or series of the library, and what of it a profile can wear.
@immutable
class AvatarTitle {
  const AvatarTitle({required this.name, this.year, this.drawn = false, this.scene, this.actors = const []});

  final String name;
  final int? year;

  /// Animated: its cast are voices, whose faces nobody knows it by.
  final bool drawn;

  /// A picture out of it, without its name written across.
  final AvatarChoice? scene;
  final List<AvatarChoice> actors;
}

/// The pictures a profile can choose from, besides those that come with the
/// app: characters by the title they are from, scenes and actors.
///
/// The characters of the library's anime come from AniList, which shows them
/// to anyone and is told only the titles. After them come those of the anime
/// most people know. They are asked for in parts, as someone gets to them.
class AvatarGallery extends ChangeNotifier {
  AvatarGallery({required this._titles, http.Client? client, this._wait = Future.delayed})
    : _client = client ?? httpClient.inner;

  final Future<List<AvatarTitle>> Function() _titles;
  final http.Client _client;
  final Future<void> Function(Duration) _wait;

  final List<AvatarShelf> characters = [];
  List<AvatarChoice> scenes = const [];
  List<AvatarChoice> actors = const [];

  bool _loading = false;
  bool _libraryRead = false;
  bool _libraryFailed = false;
  bool _disposed = false;

  /// The library could not be read. Characters may still come.
  bool get libraryFailed => _libraryFailed;
  bool get libraryRead => _libraryRead;

  final List<AvatarTitle> _wanted = [];
  final List<int> _known = [..._popularAnime];
  final Set<int> _shownAnime = {};
  final Set<int> _shownCharacters = {};

  bool get hasMoreCharacters => !_libraryRead || _wanted.isNotEmpty || _known.isNotEmpty;

  /// Where AniList keeps the pictures of its characters.
  static const charactersFrom = 'https://s4.anilist.co/file/anilistcdn/character/';

  static const _titlesAtOnce = 10;
  static const _knownAtOnce = 12;
  static const _mostCharacters = 14;

  Future<void> load() async {
    if (_loading || _libraryRead) return;
    _loading = true;
    try {
      final titles = await _titles();
      scenes = [for (final title in titles) ?title.scene];
      final seen = <String>{};
      actors = [
        for (final title in titles)
          if (!title.drawn)
            for (final actor in title.actors)
              if (seen.add(actor.value)) actor,
      ];
      _wanted.addAll(titles.where((title) => title.drawn));
    } catch (error, stackTrace) {
      appLogger.w('Profile pictures not loaded', error: error, stackTrace: stackTrace);
      _libraryFailed = true;
    }
    _libraryRead = true;
    _loading = false;
    _tell();
    await loadMoreCharacters();
  }

  /// Brings the next few shelves of characters.
  Future<void> loadMoreCharacters() async {
    if (_loading || !_libraryRead) return;
    _loading = true;
    final before = characters.length;
    try {
      while (hasMoreCharacters && characters.length == before && !_disposed) {
        if (_wanted.isNotEmpty) {
          final asked = _take(_wanted, _titlesAtOnce);
          _addFound(
            asked,
            await _ask(_searchFor(asked.length), {for (final (i, title) in asked.indexed) 'n$i': title.name}),
          );
        } else {
          final asked = _take(_known, _knownAtOnce);
          _addKnown(asked, await _ask(_knownQuery, {'ids': asked}));
        }
      }
    } on ListSiteException {
      // AniList is away. What is there already stays, and nothing else is asked.
      _wanted.clear();
      _known.clear();
    }
    _loading = false;
    _tell();
  }

  static List<T> _take<T>(List<T> from, int most) {
    final taken = from.take(most).toList();
    from.removeRange(0, taken.length);
    return taken;
  }

  Future<Map<String, dynamic>> _ask(String query, Map<String, Object?> variables) async {
    final answer = await askAniList(_client, query, variables, wait: _wait, mostWaits: 1);
    final data = answer is Map ? answer['data'] : null;
    return data is Map<String, dynamic> ? data : const {};
  }

  void _addFound(List<AvatarTitle> asked, Map<String, dynamic> answer) {
    for (final (i, title) in asked.indexed) {
      final media = _mediaOf(answer['a$i']);
      final entries = {for (final item in media) ?KnownAnime.fromAniList(item): item};
      final match = bestAnime(
        WrittenName('${title.name}${title.year == null ? '' : ' (${title.year})'}'),
        entries.keys,
      );
      if (match == null || !match.exact) continue;
      _addShelf(title.name, entries.entries.firstWhere((entry) => identical(entry.key.entry, match.entry)).value);
    }
  }

  void _addKnown(List<int> asked, Map<String, dynamic> answer) {
    final byId = {for (final item in _mediaOf(answer['known'])) item['id']: item};
    for (final id in asked) {
      final media = byId[id];
      final title = media?['title'];
      if (media == null || title is! Map) continue;
      final name = title['english'] ?? title['romaji'];
      if (name is String) _addShelf(name, media);
    }
  }

  static List<Map<String, dynamic>> _mediaOf(Object? page) => [
    if (page case {'media': final List<dynamic> media}) ...media.whereType<Map<String, dynamic>>(),
  ];

  void _addShelf(String title, Map<String, dynamic> media) {
    final id = media['id'];
    if (id is! int || !_shownAnime.add(id)) return;
    final people = [
      if (media['characters'] case {'nodes': final List<dynamic> nodes})
        for (final node in nodes)
          if (node
              case {'id': final int id, 'name': {'full': final String name}, 'image': {'large': final String picture}}
              when picture.startsWith(charactersFrom) &&
                  !picture.endsWith('/default.jpg') &&
                  name != 'Narrator' &&
                  !_shownCharacters.contains(id))
            (id: id, choice: AvatarChoice(name: name.trim(), value: picture)),
    ];
    // Another season or film of one that is there, with hardly anyone new.
    if (people.length < 2) return;
    _shownCharacters.addAll(people.map((person) => person.id));
    characters.add(AvatarShelf(title: title, choices: [for (final person in people) person.choice]));
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  static const _fields =
      'id idMal format popularity synonyms startDate { year } title { english romaji native } '
      'characters(sort: [ROLE, RELEVANCE, ID], perPage: $_mostCharacters) { nodes { id name { full } image { large } } }';

  static String _searchFor(int titles) =>
      'query (${[for (var i = 0; i < titles; i++) '\$n$i: String'].join(', ')}) { '
      '${[for (var i = 0; i < titles; i++) 'a$i: Page(perPage: 3) { media(search: \$n$i, type: ANIME, sort: SEARCH_MATCH) { $_fields } }'].join(' ')} }';

  static const _knownQuery =
      'query (\$ids: [Int]) { known: Page(perPage: $_knownAtOnce) { media(id_in: \$ids, type: ANIME) { $_fields } } }';

  /// The anime most people know, by their number on AniList.
  static const _popularAnime = [
    21, // One Piece
    1735, // Naruto: Shippuden
    113415, // Jujutsu Kaisen
    101922, // Demon Slayer
    16498, // Attack on Titan
    813, // Dragon Ball Z
    1535, // Death Note
    127230, // Chainsaw Man
    21459, // My Hero Academia
    11061, // Hunter x Hunter
    140960, // Spy x Family
    154587, // Frieren
    269, // Bleach
    5114, // Fullmetal Alchemist: Brotherhood
    21087, // One-Punch Man
    151807, // Solo Leveling
    20605, // Tokyo Ghoul
    20464, // Haikyu!!
    137822, // Blue Lock
    171018, // Dan Da Dan
    527, // Pokémon
    199, // Spirited Away
    431, // Howl's Moving Castle
    523, // My Neighbor Totoro
    21519, // Your Name.
    1, // Cowboy Bebop
    30, // Neon Genesis Evangelion
    21355, // Re:Zero
    21507, // Mob Psycho 100
    150672, // Oshi no Ko
    161645, // The Apothecary Diaries
    20474, // JoJo's Bizarre Adventure: Stardust Crusaders
    11757, // Sword Art Online
    97940, // Black Clover
    6702, // Fairy Tail
    1575, // Code Geass
    9253, // Steins;Gate
    101921, // Kaguya-sama: Love is War
    130003, // Bocchi the Rock!
    530, // Sailor Moon
  ];
}
