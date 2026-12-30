import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'badge_kind.dart';

/// When a badge was earned, and with which film or series, where one had to do
/// with it.
@immutable
class EarnedBadge {
  const EarnedBadge(this.kind, {required this.at, this.title});

  final BadgeKind kind;
  final DateTime at;
  final String? title;
}

/// What is kept of one badge.
typedef BadgeRecord = ({int at, String? title});

/// The badges one person has, latest first.
///
/// Kept as a JSON object of id to `[epoch milliseconds, title]`, the title
/// left out where there is none. The same text serves for other people's.
@immutable
class EarnedBadges {
  const EarnedBadges._(this.all);

  static const none = EarnedBadges._([]);

  /// Leaves out what this version does not know, and is empty for a text that
  /// is none of ours.
  factory EarnedBadges.decode(String? encoded) => EarnedBadges.of(decodeRecords(encoded));

  factory EarnedBadges.of(Map<String, BadgeRecord> records) => EarnedBadges._(
    List.unmodifiable(
      [
        for (final MapEntry(:key, :value) in records.entries)
          if (BadgeKind.of(key) case final kind?)
            EarnedBadge(kind, at: DateTime.fromMillisecondsSinceEpoch(value.at), title: value.title),
      ]..sort((a, b) {
        final byDate = b.at.compareTo(a.at);
        return byDate != 0 ? byDate : a.kind.index.compareTo(b.kind.index);
      }),
    ),
  );

  final List<EarnedBadge> all;

  bool get isEmpty => all.isEmpty;
  int get length => all.length;

  EarnedBadge? operator [](BadgeKind kind) => all.where((badge) => badge.kind == kind).firstOrNull;

  /// With the ones this version does not know, so that they can be written
  /// back.
  static Map<String, BadgeRecord> decodeRecords(String? encoded) {
    if (encoded == null || encoded.isEmpty) return {};
    try {
      final json = jsonDecode(encoded);
      if (json is! Map<String, dynamic>) return {};
      return {
        for (final MapEntry(:key, :value) in json.entries)
          key: ?switch (value) {
            [final int at, final String title, ...] => (at: at, title: title),
            [final int at, ...] => (at: at, title: null),
            _ => null,
          },
      };
    } on FormatException {
      return {};
    }
  }

  static String encodeRecords(Map<String, BadgeRecord> records) => jsonEncode({
    for (final MapEntry(:key, value: (:at, :title)) in records.entries) key: [at, ?title],
  });
}
