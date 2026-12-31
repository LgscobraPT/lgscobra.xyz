import 'package:flutter/foundation.dart';

import '../profiles/avatar_gallery.dart';
import '../profiles/builtin_avatar.dart';
import '../profiles/famous_faces.dart';
import '../profiles/profile.dart';
import '../services/jellyfin_mappers.dart';
import '../utils/json_utils.dart';
import 'scenes.dart';

/// Someone on the server, as its add-on (jellyfin-addon/) tells of them.
///
/// Titles are ids: they are looked up with the account of whoever is looking,
/// so nobody learns of a title their own account may not see.
@immutable
class Person {
  const Person({
    required this.id,
    required this.name,
    this.account,
    this.picture,
    this.isPrivate = false,
    this.isMe = false,
    this.isOwner = false,
    this.isOnline = false,
    this.lastSeen,
    this.now,
    this.latest,
    this.line,
    this.light,
    this.banner,
  });

  /// The account, and for an extra profile a dot and its own id.
  final String id;
  final String name;

  /// Whose account it is; null for the account itself.
  final String? account;

  /// What a [Profile] keeps in its picture field.
  final String? picture;
  final bool isPrivate;
  final bool isMe;

  /// Whether the server is theirs. The server says so, nobody can of themselves.
  final bool isOwner;
  final bool isOnline;
  final DateTime? lastSeen;
  final NowWatching? now;
  final LastWatched? latest;

  /// What they say about themselves.
  final String? line;

  /// Name of the colour of their page; see `PersonLight`.
  final String? light;

  /// The scene at the top of their page. None either when whoever is looking
  /// may not see what it is from.
  final Scene? banner;

  /// For the widgets that draw a profile's picture.
  Profile get asProfile =>
      Profile.local(id: 'person-$id', displayName: name, avatarThumbUrl: picture, createdAt: _never);
  static final _never = DateTime.fromMillisecondsSinceEpoch(0);

  static Person? fromJson(Object? json, {required String baseUrl}) {
    if (json is! Map<String, dynamic>) return null;
    if (json case {'Id': final String id, 'Name': final String name}) {
      return Person(
        id: id,
        name: name,
        account: json['Account'] as String?,
        picture: _pictureOf(json, id, baseUrl),
        isPrivate: json['Private'] == true,
        isMe: json['Me'] == true,
        isOwner: json['Owner'] == true,
        isOnline: json['Online'] == true,
        lastSeen: _date(json['LastSeen']),
        now: NowWatching.fromJson(json['Now']),
        latest: LastWatched.fromJson(json['Latest']),
        line: json['Line'] as String?,
        light: json['Light'] as String?,
        banner: Scene.fromJson(json['Banner']),
      );
    }
    return null;
  }

  static String? _pictureOf(Map<String, dynamic> json, String id, String baseUrl) {
    if (json['Photo'] case final String tag) {
      return '$baseUrl/Lgscobra/People/${Uri.encodeComponent(id)}/Photo?tag=${Uri.encodeQueryComponent(tag)}';
    }
    // Anyone can write an address into their profile. Only the server's own and
    // those of the characters the app offers are opened, or it would tell a
    // stranger who is looking.
    if (json['Avatar'] case final String avatar
        when BuiltinAvatar.parse(avatar) != null ||
            avatar.startsWith('$baseUrl/') ||
            avatar.startsWith(AvatarGallery.charactersFrom) ||
            avatar.startsWith(FamousFaces.from)) {
      return avatar;
    }
    return jellyfinUserImageUrl(baseUrl: baseUrl, userId: id, tag: json['AccountPicture'] as String?);
  }
}

@immutable
class NowWatching {
  const NowWatching({
    required this.itemId,
    this.type,
    this.position = Duration.zero,
    this.runtime = Duration.zero,
    this.isPaused = false,
  });

  final String itemId;

  /// The server's name for the kind of thing it is, such as `Episode`.
  final String? type;

  /// When the server was asked.
  final Duration position;
  final Duration runtime;
  final bool isPaused;

  bool get isMusic => type == 'Audio';

  /// [since] is how long ago the server was asked.
  Duration positionAfter(Duration since) {
    final now = isPaused ? position : position + since;
    return runtime > Duration.zero && now > runtime ? runtime : now;
  }

  static NowWatching? fromJson(Object? json) => switch (json) {
    {'ItemId': final String id} => NowWatching(
      itemId: id,
      type: json['Type'] as String?,
      position: _ticks(json['PositionTicks']),
      runtime: _ticks(json['RunTimeTicks']),
      isPaused: json['Paused'] == true,
    ),
    _ => null,
  };
}

/// A title someone was at, and whether they saw the end of it.
@immutable
class LastWatched {
  const LastWatched({required this.itemId, required this.finished, required this.at});

  final String itemId;
  final bool finished;
  final DateTime at;

  static LastWatched? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final id = json['ItemId'];
    final at = _date(json['At']);
    return id is String && at != null ? LastWatched(itemId: id, finished: json['Finished'] == true, at: at) : null;
  }
}

/// Where someone is in a series.
@immutable
class SeriesPlace {
  const SeriesPlace({
    required this.seriesId,
    required this.episodeId,
    this.season,
    this.number,
    this.finished = false,
    this.progress = 0,
    this.seen = 0,
    this.episodes = 0,
    this.at,
    this.seasons = const [],
  });

  final String seriesId;

  /// The episode they were at last.
  final String episodeId;
  final int? season;
  final int? number;

  /// Whether they saw the end of that episode.
  final bool finished;

  /// How far into it they are, from 0 to 1.
  final double progress;

  /// Episodes watched, out of [episodes] on the server.
  final int seen;
  final int episodes;
  final DateTime? at;

  /// Empty when the server's add-on is an older one.
  final List<SeasonMarks> seasons;

  /// Episodes whoever is looking has watched; null on their own page.
  int? get mySeen => seasons.isEmpty || seasons.first.mine == null
      ? null
      : seasons.fold<int>(0, (sum, season) => sum + season.mine!.where((seen) => seen).length);

  bool get isComplete => episodes > 0 && seen >= episodes;

  static SeriesPlace? fromJson(Object? json) => switch (json) {
    {'SeriesId': final String series, 'EpisodeId': final String episode} => SeriesPlace(
      seriesId: series,
      episodeId: episode,
      season: flexibleInt(json['Season']),
      number: flexibleInt(json['Number']),
      finished: json['Finished'] == true,
      progress: ((json['Progress'] as num?)?.toDouble() ?? 0).clamp(0, 1),
      seen: flexibleInt(json['Seen']) ?? 0,
      episodes: flexibleInt(json['Episodes']) ?? 0,
      at: _date(json['At']),
      seasons: SeasonMarks.listFrom(json as Map<String, dynamic>),
    ),
    _ => null,
  };
}

/// Which episodes of a season were watched, in their order.
@immutable
class SeasonMarks {
  const SeasonMarks({required this.number, required this.seen, this.mine});

  final int number;
  final List<bool> seen;

  /// By whoever is looking; null on their own page.
  final List<bool>? mine;

  static List<SeasonMarks> listFrom(Map<String, dynamic> json) {
    final numbers = _list(json['Seasons']);
    final marks = _list(json['Marks']);
    final mine = json['Mine'] is List ? _list(json['Mine']) : null;
    if (marks.length != numbers.length || (mine != null && mine.length != marks.length)) return const [];
    return [
      for (final (i, number) in numbers.indexed)
        SeasonMarks(
          number: flexibleInt(number) ?? 0,
          seen: _marks(marks[i]),
          mine: mine == null ? null : _marks(mine[i]),
        ),
    ];
  }

  static List<bool> _marks(Object? text) => [for (final mark in '$text'.codeUnits) mark == 0x31];
}

/// What someone's profile page shows. Only [person] when it is private.
@immutable
class PersonProfile {
  const PersonProfile({
    required this.person,
    this.watched = Duration.zero,
    this.thisWeek = Duration.zero,
    this.films = 0,
    this.episodes = 0,
    this.series = const [],
    this.recent = const [],
    this.favorites = const [],
    this.genres = const [],
    this.shared = const [],
    this.since,
    this.badges,
    this.days = const [],
    this.hours = const [],
    this.picks = const [],
    this.alike,
    this.commonGenres = const [],
    this.sharedFilms = 0,
    this.sharedSeries = 0,
    this.tips = const [],
    this.removed = const [],
  });

  final Person person;
  final Duration watched;

  /// Over the last seven days.
  final Duration thisWeek;
  final int films;
  final int episodes;

  final List<SeriesPlace> series;
  final List<LastWatched> recent;
  final List<String> favorites;
  final List<({String name, Duration watched})> genres;

  /// Titles whoever is looking has watched too, series first.
  final List<String> shared;

  /// The first date there is.
  final DateTime? since;

  /// As the badges save it (`badges-…` in the account's own rows).
  final String? badges;

  /// Days of the last year with something in them, first to last.
  final List<({DateTime day, Duration watched})> days;

  /// Watched in each hour of the day, midnight first. Empty when the server's
  /// add-on is an older one.
  final List<Duration> hours;

  /// The few titles they put up on their page.
  final List<String> picks;

  /// How near their taste is to that of whoever is looking, 1 to 99; null
  /// while there is too little to tell.
  final int? alike;

  /// What both watch most.
  final List<String> commonGenres;
  final int sharedFilms;
  final int sharedSeries;

  /// Watched by them and not by whoever is looking.
  final List<String> tips;

  /// Titles they took off their page; only on their own.
  final List<String> removed;

  bool get isEmpty => films == 0 && episodes == 0 && watched < const Duration(minutes: 1);

  static PersonProfile? fromJson(Object? json, {required String baseUrl}) {
    if (json is! Map<String, dynamic>) return null;
    final person = Person.fromJson(json['Person'], baseUrl: baseUrl);
    if (person == null) return null;
    final totals = json['Totals'] is Map<String, dynamic> ? json['Totals'] as Map<String, dynamic> : const {};
    final shared = json['Shared'] is Map<String, dynamic> ? json['Shared'] as Map<String, dynamic> : const {};
    return PersonProfile(
      person: person,
      watched: _ticks(totals['WatchedTicks']),
      thisWeek: _ticks(totals['WeekTicks']),
      films: flexibleInt(totals['Films']) ?? 0,
      episodes: flexibleInt(totals['Episodes']) ?? 0,
      series: [for (final place in _list(json['Series'])) ?SeriesPlace.fromJson(place)],
      recent: [for (final title in _list(json['Recent'])) ?LastWatched.fromJson(title)],
      favorites: _list(json['Favorites']).whereType<String>().toList(),
      genres: [
        for (final genre in _list(json['Genres']))
          if (genre case {'Name': final String name}) (name: name, watched: _ticks(genre['WatchedTicks'])),
      ],
      shared: _list(shared['ItemIds']).whereType<String>().toList(),
      since: _date(json['Since']),
      badges: json['Badges'] as String?,
      days: [
        for (final day in _list(json['Days']))
          if (day case {'Day': final String text})
            if (DateTime.tryParse(text) case final date?) (day: date, watched: _ticks(day['WatchedTicks'])),
      ],
      hours: switch (_list(json['Hours'])) {
        final hours when hours.length == 24 => [for (final hour in hours) _ticks(hour)],
        _ => const [],
      },
      picks: _list(json['Picks']).whereType<String>().toList(),
      alike: flexibleInt(shared['Alike']),
      commonGenres: _list(shared['Genres']).whereType<String>().toList(),
      sharedFilms: flexibleInt(shared['Films']) ?? 0,
      sharedSeries: flexibleInt(shared['Series']) ?? 0,
      tips: _list(json['Tips']).whereType<String>().toList(),
      removed: _list(json['Removed']).whereType<String>().toList(),
    );
  }
}

List<Object?> _list(Object? json) => json is List ? json : const [];

Duration _ticks(Object? value) => Duration(microseconds: ((value as num?) ?? 0) ~/ 10);

DateTime? _date(Object? value) => value is String ? DateTime.tryParse(value)?.toLocal() : null;
