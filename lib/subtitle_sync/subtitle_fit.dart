import 'package:collection/collection.dart';

/// How the subtitles of one file have to move to go with a film.
///
/// Mostly that is one delay for the whole film. Subtitles made for a film that
/// runs at another speed drift, and those made for another cut jump where a
/// scene is longer or missing, so the delay can change along the way.
final class SubtitleFit {
  const SubtitleFit(this.pieces);

  SubtitleFit.shift(double seconds) : pieces = [SubtitleFitPiece(from: 0, shift: seconds)];

  /// In order; the first one starts with the film.
  final List<SubtitleFitPiece> pieces;

  /// Whether one delay is enough for the whole film.
  bool get isSteady => pieces.length == 1 && pieces.first.rate == 1;

  /// The delay at [moment] of the film, in seconds.
  double delayAt(double moment) {
    var piece = pieces.first;
    for (final next in pieces) {
      if (next.from > moment) break;
      piece = next;
    }
    return moment - (moment - piece.shift) / piece.rate;
  }

  /// When a line meant for [time] is shown.
  double shownAt(double time) {
    for (final piece in pieces.reversed) {
      final shown = time * piece.rate + piece.shift;
      if (shown >= piece.from) return shown;
    }
    return time * pieces.first.rate + pieces.first.shift;
  }

  /// The same, with every line [seconds] later.
  SubtitleFit later(double seconds) => SubtitleFit([
    for (final piece in pieces) SubtitleFitPiece(from: piece.from, shift: piece.shift + seconds, rate: piece.rate),
  ]);

  List<Object> toJson() => [
    for (final piece in pieces) [piece.from, piece.shift, piece.rate],
  ];

  static SubtitleFit? fromJson(Object? json) {
    if (json is! List || json.isEmpty) return null;
    final pieces = <SubtitleFitPiece>[];
    for (final piece in json) {
      if (piece case [final num from, final num shift, final num rate] when rate > 0) {
        pieces.add(SubtitleFitPiece(from: from.toDouble(), shift: shift.toDouble(), rate: rate.toDouble()));
      } else {
        return null;
      }
    }
    return SubtitleFit(pieces);
  }

  @override
  bool operator ==(Object other) =>
      other is SubtitleFit && const ListEquality<SubtitleFitPiece>().equals(other.pieces, pieces);

  @override
  int get hashCode => Object.hashAll(pieces);

  @override
  String toString() => 'SubtitleFit(${pieces.join(', ')})';
}

/// From [from] on, in seconds of the film, a line meant for the time t is shown
/// at t times [rate], plus [shift].
final class SubtitleFitPiece {
  const SubtitleFitPiece({required this.from, required this.shift, this.rate = 1});

  final double from;
  final double shift;
  final double rate;

  @override
  bool operator ==(Object other) =>
      other is SubtitleFitPiece && other.from == from && other.shift == shift && other.rate == rate;

  @override
  int get hashCode => Object.hash(from, shift, rate);

  @override
  String toString() => '${from.toStringAsFixed(1)}s: x$rate + ${shift.toStringAsFixed(2)}s';
}
