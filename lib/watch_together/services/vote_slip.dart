import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'vote_board.dart';

/// Where the host's vote stands.
enum VoteStage { open, decided, cancelled }

/// What one participant says about the vote: the titles they suggest and the
/// ones they vote for, and from the host also where the vote stands.
///
/// It travels as a [VoteBoard] note:
/// `Movie night · 1.<seat>.<round>.<stage>.<suggestions>.<votes>`. Everyone on
/// the server can read it, so the seat is a hash that only people in the room
/// can match to its code and participants.
@immutable
class VoteSlip {
  const VoteSlip({required this.round, this.stage, this.winner, this.suggestions = const [], this.votes = const {}});

  /// Four symbols that tell one vote from the next.
  final String round;

  /// Only on the host's slip.
  final VoteStage? stage;

  /// The [titleRef] that won, once [stage] is decided.
  final String? winner;

  /// Item ids, oldest first.
  final List<String> suggestions;

  /// The [titleRef]s of the titles voted for.
  final Set<String> votes;

  static const int maxSuggestions = 3;

  /// The most titles a vote can hold: what fits a note of votes for all.
  static const int maxTitles = 24;

  static const _prefix = 'Movie night · 1.';
  static final _pattern = RegExp(
    r'^Movie night · 1\.([\w-]{8})\.([\w-]{4})\.(-|o|x|d([\w-]{4}))\.((?:[\w-]{22}){0,3})\.((?:[\w-]{4}){0,24})$',
  );
  static final _itemId = RegExp(r'^[0-9a-f]{32}$');

  /// The mark of participant [peerId] of the room with [roomCode].
  static String seatOf(String roomCode, String peerId) => _hash('$roomCode/$peerId', 6);

  /// [itemId] in the short form that votes use.
  static String titleRef(String itemId) => _hash(normalizeId(itemId) ?? itemId, 3);

  /// [itemId] as slips hold it, or null when it is not a Jellyfin item id.
  static String? normalizeId(String itemId) {
    final id = itemId.replaceAll('-', '').toLowerCase();
    return _itemId.hasMatch(id) ? id : null;
  }

  static String _hash(String text, int bytes) =>
      base64Url.encode(sha256.convert(utf8.encode(text)).bytes.sublist(0, bytes));

  String encode(String seat) {
    final stage = switch (this.stage) {
      null => '-',
      VoteStage.open => 'o',
      VoteStage.decided => 'd$winner',
      VoteStage.cancelled => 'x',
    };
    final note =
        '$_prefix$seat.$round.$stage.'
        '${suggestions.take(maxSuggestions).map(_packId).join()}.${votes.take(maxTitles).join()}';
    assert(note.length <= VoteBoard.maxNoteLength);
    return note;
  }

  /// The slip in [note] and the seat it is from; null for any other note.
  static ({String seat, VoteSlip slip})? decode(String note) {
    final match = _pattern.firstMatch(note);
    if (match == null) return null;
    final stage = match[3]!;
    return (
      seat: match[1]!,
      slip: VoteSlip(
        round: match[2]!,
        stage: switch (stage[0]) {
          'o' => VoteStage.open,
          'd' => VoteStage.decided,
          'x' => VoteStage.cancelled,
          _ => null,
        },
        winner: match[4],
        suggestions: [for (final packed in _chunks(match[5]!, 22)) _unpackId(packed)],
        votes: _chunks(match[6]!, 4).toSet(),
      ),
    );
  }

  static String _packId(String id) {
    final bytes = Uint8List.fromList([for (var i = 0; i < 32; i += 2) int.parse(id.substring(i, i + 2), radix: 16)]);
    return base64Url.encode(bytes).substring(0, 22);
  }

  static String _unpackId(String packed) => [
    // The last symbol carries four spare bits, which a decoder may insist are 0.
    for (final byte in base64Url.decode('${packed.substring(0, 21)}${_clean(packed[21])}=='))
      byte.toRadixString(16).padLeft(2, '0'),
  ].join();

  static const _alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';
  static String _clean(String symbol) => _alphabet[_alphabet.indexOf(symbol) & 0x30];

  static Iterable<String> _chunks(String text, int size) sync* {
    for (var i = 0; i < text.length; i += size) {
      yield text.substring(i, i + size);
    }
  }
}
