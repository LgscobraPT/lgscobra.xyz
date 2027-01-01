import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../media/episodes_ahead.dart';
import '../media/media_item.dart';

/// An episode on the device that [SmartPlan] put there.
@immutable
class HeldEpisode {
  const HeldEpisode({
    required this.seriesId,
    required this.bytes,
    required this.wantedAt,
    this.parked = false,
    this.triedAt,
  });

  final String seriesId;

  /// As planned. The finished file can differ a little, which must not count:
  /// the same episode would be fetched and thrown away in turns.
  final int bytes;

  /// When it was last one of the next episodes.
  final DateTime wantedAt;

  /// Stopped by the app until there is Wi-Fi again.
  final bool parked;

  /// When a failed download was last started again.
  final DateTime? triedAt;

  HeldEpisode copyWith({DateTime? wantedAt, bool? parked, DateTime? triedAt}) => HeldEpisode(
    seriesId: seriesId,
    bytes: bytes,
    wantedAt: wantedAt ?? this.wantedAt,
    parked: parked ?? this.parked,
    triedAt: triedAt ?? this.triedAt,
  );

  Map<String, Object?> toJson() => {
    's': seriesId,
    'b': bytes,
    'w': wantedAt.millisecondsSinceEpoch,
    if (parked) 'p': 1,
    't': ?triedAt?.millisecondsSinceEpoch,
  };

  static HeldEpisode? fromJson(Object? json) => switch (json) {
    {'s': final String seriesId, 'b': final int bytes, 'w': final int wantedAt} => HeldEpisode(
      seriesId: seriesId,
      bytes: bytes,
      wantedAt: DateTime.fromMillisecondsSinceEpoch(wantedAt),
      parked: json['p'] == 1,
      triedAt: json['t'] is int ? DateTime.fromMillisecondsSinceEpoch(json['t'] as int) : null,
    ),
    _ => null,
  };
}

/// Which episodes to put on the device and which to take off it again.
///
/// Every series gets its next episode before any gets a second one. Within a
/// series nothing is skipped: episode 5 is of no use without episode 4.
@immutable
class SmartPlan {
  const SmartPlan({
    required this.fetch,
    required this.remove,
    required this.next,
    required this.limitReached,
    required this.deviceFull,
  });

  /// In the order they should arrive.
  final List<MediaItem> fetch;

  /// Keys out of what is held, never anything else.
  final Set<String> remove;

  /// Keys of every episode coming up, whoever downloaded it.
  final Set<String> next;

  /// Something coming up did not fit in what may be used.
  final bool limitReached;

  /// Something would have fitted there, but not on the device.
  final bool deviceFull;

  /// The device keeps this much for everything else.
  static const reserve = 2 * 1024 * 1024 * 1024;

  /// An episode nobody is heading for any more goes after this long. Until
  /// then it may be a server that forgot its libraries for a while.
  static const keepSpareFor = Duration(days: 14);

  /// [series] come latest watched first. [held] is what the plan may take
  /// away again, [taken] what it must leave alone: episodes downloaded by
  /// hand, or thrown out by hand. [leftOut] are series someone does not want
  /// here. [limit] is for all held episodes together, [free] is what the
  /// device has left.
  static SmartPlan of({
    required List<SeriesAhead> series,
    required Map<String, HeldEpisode> held,
    required Set<String> taken,
    required Set<String> finished,
    required Set<String> leftOut,
    required DateTime now,
    int? limit,
    int? free,
  }) {
    final remove = {
      for (final MapEntry(:key, :value) in held.entries)
        if (finished.contains(key) || leftOut.contains(value.seriesId)) key,
    };
    final wanted = [
      for (final one in series)
        if (!leftOut.contains(one.id)) one,
    ];
    final next = {for (final one in wanted) ...one.episodes.map((episode) => episode.globalKey)};

    final closed = <String>{};
    final fetch = <({SeriesAhead series, MediaItem episode})>[];
    var room = limit;
    final longest = wanted.fold(0, (most, one) => math.max(most, one.episodes.length));
    for (var turn = 0; turn < longest; turn++) {
      for (final one in wanted) {
        final episode = one.episodes.elementAtOrNull(turn);
        if (episode == null) continue;
        final key = episode.globalKey;
        if (taken.contains(key) || remove.contains(key)) continue;
        final bytes = held[key]?.bytes ?? episode.bytesToTakeAlong;
        if (closed.contains(one.id) || (room != null && bytes > room)) {
          closed.add(one.id);
          if (held.containsKey(key)) remove.add(key);
          continue;
        }
        if (room != null) room -= bytes;
        if (!held.containsKey(key)) fetch.add((series: one, episode: episode));
      }
    }

    // What is left over from before stays while nothing else needs the room.
    final spares = held.keys.where((key) => !next.contains(key) && !remove.contains(key)).toList()
      ..sort((a, b) => held[b]!.wantedAt.compareTo(held[a]!.wantedAt));
    final keep = <String>[];
    for (final key in spares) {
      final spare = held[key]!;
      if (now.difference(spare.wantedAt) > keepSpareFor || (room != null && spare.bytes > room)) {
        remove.add(key);
      } else {
        if (room != null) room -= spare.bytes;
        keep.add(key);
      }
    }

    final full = <String>{};
    final fits = <MediaItem>[];
    var left = free == null ? null : free - reserve + remove.fold(0, (sum, key) => sum + held[key]!.bytes);
    for (final (series: one, :episode) in fetch) {
      if (full.contains(one.id)) continue;
      if (left != null) {
        final bytes = episode.bytesToTakeAlong;
        if (bytes > left + keep.fold(0, (sum, key) => sum + held[key]!.bytes)) {
          full.add(one.id);
          continue;
        }
        while (bytes > left!) {
          final oldest = keep.removeLast();
          remove.add(oldest);
          left += held[oldest]!.bytes;
        }
        left -= bytes;
      }
      fits.add(episode);
    }
    return SmartPlan(
      fetch: fits,
      remove: remove,
      next: next,
      limitReached: closed.isNotEmpty,
      deviceFull: full.isNotEmpty,
    );
  }
}
