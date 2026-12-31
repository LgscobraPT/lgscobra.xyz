import 'dart:convert';

import 'package:flutter/foundation.dart';

/// What kind of thing someone watches on, as the offer names it.
enum SpotDeviceKind { phone, tablet, tv, pc, mac }

@immutable
class SpotDevice {
  const SpotDevice({required this.id, required this.kind});

  final String id;
  final SpotDeviceKind kind;
}

enum SpotState { playing, paused, stopped }

/// Where one device is in one title.
@immutable
class Spot {
  const Spot({
    required this.itemId,
    required this.position,
    required this.duration,
    required this.state,
    required this.at,
    required this.began,
    required this.device,
    this.rate = 1,
    this.takenFrom,
  });

  final String itemId;

  /// Where it was at [at].
  final Duration position;
  final Duration duration;
  final SpotState state;

  /// Epoch milliseconds, by the clock of [device].
  final int at;

  /// When this viewing began there, which tells it from the next one.
  final int began;
  final SpotDevice device;
  final double rate;

  /// The device this one took over from.
  final String? takenFrom;

  bool get isPlaying => state == SpotState.playing;
  bool get isStopped => state == SpotState.stopped;

  /// A device that plays says so every [whilePlaying], and one that holds
  /// still every [whilePaused]. Silent for longer than that, it is gone.
  static const whilePlaying = Duration(seconds: 30);
  static const whilePaused = Duration(minutes: 5);

  Duration age(DateTime now) {
    final age = now.millisecondsSinceEpoch - at;
    // Two clocks are never quite the same.
    return Duration(milliseconds: age < 0 ? 0 : age);
  }

  /// Where it is by now. No further on than it can be without having said so.
  Duration positionAt(DateTime now) {
    if (!isPlaying) return position;
    final since = age(now);
    if (since > whilePlaying * 1.5) return position;
    final moved = position + since * rate;
    return duration > Duration.zero && moved > duration ? duration : moved;
  }

  /// [other] tells of the same viewing on the same device.
  bool isSameViewingAs(Spot other) => other.device.id == device.id && other.itemId == itemId && other.began == began;

  /// Below this nobody has got into it, and starting over costs nothing.
  static const _atLeast = Duration(minutes: 1);

  /// Longer than this is a film, whose credits are a smaller part of it.
  static const _film = Duration(hours: 1);

  /// Far enough in, and not at the credits yet.
  bool get isUnderWay {
    if (position < _atLeast) return false;
    if (duration <= Duration.zero) return true;
    return position.inMilliseconds < duration.inMilliseconds * (duration >= _film ? 0.95 : 0.9);
  }

  Spot copyWith({Duration? position, SpotState? state, int? at}) => Spot(
    itemId: itemId,
    position: position ?? this.position,
    duration: duration,
    state: state ?? this.state,
    at: at ?? this.at,
    began: began,
    device: device,
    rate: rate,
    takenFrom: takenFrom,
  );

  Map<String, Object?> toJson() => {
    'i': itemId,
    'p': position.inMilliseconds,
    'd': duration.inMilliseconds,
    's': state.name,
    'at': at,
    'b': began,
    'by': device.id,
    'k': device.kind.name,
    if (rate != 1) 'r': rate,
    'f': ?takenFrom,
  };

  static Spot? fromJson(Object? json) => switch (json) {
    {
      'i': final String itemId,
      'p': final int position,
      'd': final int duration,
      's': final String state,
      'at': final int at,
      'b': final int began,
      'by': final String deviceId,
      'k': final String kind,
    } =>
      Spot(
        itemId: itemId,
        position: Duration(milliseconds: position),
        duration: Duration(milliseconds: duration),
        state: SpotState.values.asNameMap()[state] ?? SpotState.stopped,
        at: at,
        began: began,
        device: SpotDevice(id: deviceId, kind: SpotDeviceKind.values.asNameMap()[kind] ?? SpotDeviceKind.pc),
        rate: (json['r'] as num?)?.toDouble() ?? 1,
        takenFrom: json['f'] as String?,
      ),
    _ => null,
  };

  String encode() => jsonEncode(toJson());

  static Spot? decode(String? encoded) {
    if (encoded == null || encoded.isEmpty) return null;
    try {
      return fromJson(jsonDecode(encoded));
    } on FormatException {
      return null;
    }
  }

  @override
  String toString() => 'Spot($itemId, ${state.name} at $position on ${device.kind.name})';
}
