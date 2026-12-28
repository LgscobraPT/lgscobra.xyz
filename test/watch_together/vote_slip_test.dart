import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/watch_together/services/vote_board.dart';
import 'package:plezy/watch_together/services/vote_slip.dart';

String _id(int i) => i.toRadixString(16).padLeft(4, 'f').padLeft(32, '9');

void main() {
  final seat = VoteSlip.seatOf('K7MQ2X', 'peer-1');

  test('a slip survives its note', () {
    final slip = VoteSlip(
      round: 'aB3x',
      suggestions: ['00112233445566778899aabbccddeeff', 'ffffffffffffffffffffffffffffffff'],
      votes: {VoteSlip.titleRef(_id(1)), VoteSlip.titleRef(_id(2))},
    );
    final read = VoteSlip.decode(slip.encode(seat))!;
    expect(read.seat, seat);
    expect(read.slip.round, 'aB3x');
    expect(read.slip.stage, isNull);
    expect(read.slip.suggestions, slip.suggestions);
    expect(read.slip.votes, slip.votes);
  });

  test('the host slip carries the stage and the winner', () {
    for (final (stage, winner) in [
      (VoteStage.open, null),
      (VoteStage.cancelled, null),
      (VoteStage.decided, VoteSlip.titleRef(_id(7))),
    ]) {
      final read = VoteSlip.decode(VoteSlip(round: 'aaaa', stage: stage, winner: winner).encode(seat))!.slip;
      expect(read.stage, stage);
      expect(read.winner, winner);
    }
  });

  test('the fullest slip still fits a note', () {
    final note = VoteSlip(
      round: 'aaaa',
      stage: VoteStage.decided,
      winner: VoteSlip.titleRef(_id(0)),
      suggestions: [for (var i = 0; i < VoteSlip.maxSuggestions; i++) _id(i)],
      votes: {for (var i = 0; i < VoteSlip.maxTitles; i++) VoteSlip.titleRef(_id(i))},
    ).encode(seat);
    expect(note.length, lessThanOrEqualTo(VoteBoard.maxNoteLength));
    expect(VoteSlip.decode(note)!.slip.votes, hasLength(VoteSlip.maxTitles));
  });

  test('other groups on the server are not slips', () {
    final note = const VoteSlip(round: 'aaaa').encode(seat);
    for (final other in [
      '',
      'Movie night',
      "Ana's group",
      '$note.',
      '$note!',
      note.substring(1),
      note.replaceFirst('1.', '2.'),
    ]) {
      expect(VoteSlip.decode(other), isNull, reason: other);
    }
  });

  test('the note names neither the room nor the person', () {
    final note = const VoteSlip(round: 'aaaa').encode(seat);
    expect(note, isNot(contains('K7MQ2X')));
    expect(note, isNot(contains('peer-1')));
  });

  test('only Jellyfin item ids are taken', () {
    expect(VoteSlip.normalizeId('00112233-4455-6677-8899-AABBCCDDEEFF'), '00112233445566778899aabbccddeeff');
    expect(VoteSlip.normalizeId('12345'), isNull);
  });
}
