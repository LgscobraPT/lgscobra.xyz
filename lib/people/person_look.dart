import 'dart:convert';

import 'package:flutter/foundation.dart';

/// How someone made their page: kept in the account's own rows, where the
/// server's add-on reads it for everyone else.
@immutable
class PersonLook {
  const PersonLook({this.line = '', this.light, this.picks = const [], this.removed = const {}});

  /// What they say about themselves.
  final String line;

  /// Name of a `PersonLight`; null for the colour of the app.
  final String? light;

  /// Ids of titles, at most [mostPicks].
  final List<String> picks;

  /// Ids of titles that are not to be on the page, with when they were taken
  /// off, in epoch milliseconds. Watching one again puts it back.
  final Map<String, int> removed;

  static const mostPicks = 4;
  static const longestLine = 100;

  PersonLook copyWith({String? line, String? Function()? light, List<String>? picks, Map<String, int>? removed}) =>
      PersonLook(
        line: line ?? this.line,
        light: light == null ? this.light : light(),
        picks: picks ?? this.picks,
        removed: removed ?? this.removed,
      );

  factory PersonLook.fromRow(Map<String, String> row) => PersonLook(
    line: row['line'] ?? '',
    light: row['light'],
    picks: [
      for (final id in (row['picks'] ?? '').split(','))
        if (id.isNotEmpty) id,
    ],
    removed: _removed(row['removed']),
  );

  Map<String, String> toRow() => {
    if (line.trim().isNotEmpty) 'line': line.trim(),
    'light': ?light,
    if (picks.isNotEmpty) 'picks': picks.join(','),
    if (removed.isNotEmpty) 'removed': jsonEncode(removed),
  };

  static Map<String, int> _removed(String? text) {
    if (text == null || text.isEmpty) return const {};
    try {
      final json = jsonDecode(text);
      if (json is! Map<String, dynamic>) return const {};
      return {
        for (final MapEntry(:key, :value) in json.entries)
          if (value is num) key: value.toInt(),
      };
    } on FormatException {
      return const {};
    }
  }
}
