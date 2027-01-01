import 'package:flutter/foundation.dart';

/// An episode as the server lists it.
@immutable
class ServerEpisode {
  const ServerEpisode({required this.id, this.season, this.number, this.lastNumber, this.aired});

  final String id;
  final int? season;
  final int? number;

  /// Set when one file holds several episodes.
  final int? lastNumber;

  /// The day it was first shown, as midnight UTC.
  final DateTime? aired;

  /// Every episode in the file; none when it has no number.
  Iterable<int> get numbers sync* {
    final first = number;
    if (first == null) return;
    yield first;
    // A last number far off is a mistake in a file's name.
    if (lastNumber case final last? when last > first && last - first < 100) {
      for (var next = first + 1; next <= last; next++) {
        yield next;
      }
    }
  }
}

/// Which episodes of a series are known, by season and number.
///
/// Not by the server's id: that comes from the file's path, so replacing an
/// episode with a better copy would make it look new. Only an episode without
/// a number goes by its id.
class EpisodeNumbers {
  EpisodeNumbers();

  factory EpisodeNumbers.of(Iterable<ServerEpisode> episodes) {
    final numbers = EpisodeNumbers();
    episodes.forEach(numbers.add);
    return numbers;
  }

  final Map<int, Set<int>> _seasons = {};
  final Set<String> _ids = {};

  bool get isEmpty => _seasons.isEmpty && _ids.isEmpty;

  void add(ServerEpisode episode) {
    if (episode.number == null) {
      _ids.add(episode.id);
      return;
    }
    (_seasons[episode.season ?? 1] ??= {}).addAll(episode.numbers);
  }

  void addAll(EpisodeNumbers other) {
    for (final MapEntry(key: season, value: numbers) in other._seasons.entries) {
      (_seasons[season] ??= {}).addAll(numbers);
    }
    _ids.addAll(other._ids);
  }

  bool contains(ServerEpisode episode) {
    // Also one that had no number yet when it was first listed.
    if (_ids.contains(episode.id)) return true;
    final number = episode.number;
    if (number == null) return false;
    final season = _seasons[episode.season ?? 1];
    if (season == null || !season.contains(number)) return false;
    final last = episode.lastNumber;
    return last == null || last <= number || last - number >= 100 || season.contains(last);
  }

  /// Runs instead of single numbers: a long anime has over a thousand.
  Map<String, Object> toJson() => {
    for (final MapEntry(key: season, value: numbers) in _seasons.entries) '$season': _runs(numbers),
    if (_ids.isNotEmpty) 'ids': _ids.toList(),
  };

  static List<int> _runs(Set<int> numbers) {
    final runs = <int>[];
    for (final number in numbers.toList()..sort()) {
      if (runs.isNotEmpty && runs.last == number - 1) {
        runs.last = number;
      } else {
        runs.addAll([number, number]);
      }
    }
    return runs;
  }

  factory EpisodeNumbers.fromJson(Map<String, dynamic> json) {
    final numbers = EpisodeNumbers();
    for (final MapEntry(:key, :value) in json.entries) {
      if (value is! List) continue;
      if (key == 'ids') {
        numbers._ids.addAll(value.whereType<String>());
        continue;
      }
      final season = int.tryParse(key);
      final runs = value.whereType<int>().toList();
      if (season == null) continue;
      for (var i = 0; i + 1 < runs.length; i += 2) {
        for (var number = runs[i]; number <= runs[i + 1]; number++) {
          (numbers._seasons[season] ??= {}).add(number);
        }
      }
    }
    return numbers;
  }
}
