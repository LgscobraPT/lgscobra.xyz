import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../media/media_item.dart';
import '../../utils/app_logger.dart';
import '../models/watch_notice.dart';
import 'vote_board.dart';
import 'vote_slip.dart';

/// The server a vote runs on: its board, and its titles by id.
typedef VoteServer = ({VoteBoard board, Future<MediaItem?> Function(String itemId) fetchItem});

/// The room as the vote sees it. [people] are peer ids in the order they came.
typedef VoteRoom = ({String code, String me, String host, List<String> people});

/// A title on the ballot.
@immutable
class VoteTitle {
  const VoteTitle({required this.itemId, required this.item, required this.suggestedBy, required this.voters});

  final String itemId;

  /// Null until it is loaded, and when this account can't see it.
  final MediaItem? item;

  /// Peer ids.
  final List<String> suggestedBy;
  final List<String> voters;

  String get ref => VoteSlip.titleRef(itemId);
}

/// Movie night: the people of a room suggest titles, vote for as many as they
/// like, and the host counts.
///
/// Rooms carry playback and nothing else, so the vote runs beside the room, on
/// the server everyone is signed in to: each device puts up a [VoteSlip] and
/// reads the others'. The host's slip says that there is a vote, and how it
/// ended. A new host takes the vote over.
///
/// A slip that is missing says nothing: a phone in the background loses its
/// connection, and its slip with it, until it is back. So the last slip of
/// everyone still in the room counts.
class MovieNight {
  MovieNight({
    required this._server,
    required this._onChanged,
    required this._onNotice,
    math.Random? random,
    this.votingInterval = const Duration(seconds: 2),
    this.idleInterval = const Duration(seconds: 5),
  }) : _random = random ?? math.Random();

  final VoteServer? Function() _server;
  final VoidCallback _onChanged;
  final void Function(WatchNotice notice) _onNotice;
  final math.Random _random;

  /// How often slips are read during a vote, and by guests waiting for one.
  final Duration votingInterval;
  final Duration idleInterval;

  VoteRoom? _room;
  bool _paused = false;
  bool _disposed = false;

  /// The server refused its board; asked again only when the host starts.
  bool _forbidden = false;

  VoteSlip? _mine;
  VoteStage? _stage;
  String? _winner;
  bool _starting = false;

  /// The last slip of everyone in this round, by seat, without this device's.
  final Map<String, VoteSlip> _slips = {};

  /// The ballot in the order this device saw it, so that nothing moves away
  /// under a finger.
  final List<String> _order = [];
  final Map<String, MediaItem?> _items = {};
  final Set<String> _loading = {};
  bool _announceWinner = false;

  Timer? _timer;
  bool _reading = false;
  bool _pushing = false;

  /// What this device's note should say, what it says as far as known, and a
  /// count of its changes.
  String? _wanted;
  String? _posted;
  int _pushes = 0;

  // ---------------------------------------------------------------------------
  // State

  bool get _isHost => _room != null && _room!.host == _room!.me;
  String? get _round => _mine?.round;

  /// Whether this user could open a vote here.
  bool get canStart => _room != null && _isHost && !_starting && _server() != null;
  bool get isStarting => _starting;

  bool get isOpen => _stage == VoteStage.open;
  bool get isDecided => _stage == VoteStage.decided;

  /// The ballot; empty without a vote.
  List<VoteTitle> get ballot {
    final room = _room;
    if (room == null || _mine == null) return const [];
    final suggestedBy = <String, List<String>>{};
    final voters = <String, List<String>>{};
    for (final person in room.people) {
      final slip = _slipOf(person);
      for (final id in slip?.suggestions ?? const <String>[]) {
        (suggestedBy[id] ??= []).add(person);
      }
      for (final ref in slip?.votes ?? const <String>{}) {
        (voters[ref] ??= []).add(person);
      }
    }
    return [
      for (final id in _order)
        if (suggestedBy[id] case final people?)
          VoteTitle(
            itemId: id,
            item: _items[id],
            suggestedBy: people,
            voters: voters[VoteSlip.titleRef(id)] ?? const [],
          ),
    ];
  }

  /// The titles with the most votes; empty while there are none.
  static List<VoteTitle> leadersOf(List<VoteTitle> ballot) {
    final most = ballot.fold(0, (most, title) => math.max(most, title.voters.length));
    return most == 0 ? const [] : ballot.where((title) => title.voters.length == most).toList();
  }

  VoteTitle? get winner => isDecided ? ballot.where((title) => title.ref == _winner).firstOrNull : null;

  bool votedFor(VoteTitle title) => _mine?.votes.contains(title.ref) ?? false;
  bool suggested(VoteTitle title) => _mine?.suggestions.contains(title.itemId) ?? false;

  /// How many titles this user may still suggest.
  int get suggestionsLeft {
    final mine = _mine;
    if (mine == null || !isOpen || ballot.length >= VoteSlip.maxTitles) return 0;
    return VoteSlip.maxSuggestions - mine.suggestions.length;
  }

  /// Who voted for something that is on the ballot, by peer id.
  Set<String> get voted => {for (final title in ballot) ...title.voters};

  VoteSlip? _slipOf(String person) {
    final room = _room!;
    return person == room.me ? _mine : _slips[VoteSlip.seatOf(room.code, person)];
  }

  // ---------------------------------------------------------------------------
  // What the user does

  /// Host: opens a vote, in place of any before it.
  Future<bool> start() async {
    final server = _server();
    final room = _room;
    if (server == null || room == null || !canStart) return false;
    final slip = VoteSlip(round: _newRound(), stage: VoteStage.open);
    final note = slip.encode(VoteSlip.seatOf(room.code, room.me));
    _starting = true;
    _onChanged();
    try {
      await server.board.putNote(note);
    } catch (error, stackTrace) {
      appLogger.w('MovieNight: could not open a vote', error: error, stackTrace: stackTrace);
      if (!_disposed) _onNotice(VoteFailedNotice(forbidden: error is VoteBoardForbidden));
      return false;
    } finally {
      _starting = false;
      if (!_disposed) _onChanged();
    }
    _posted = note;
    if (_disposed || _room?.code != room.code || !_isHost) {
      // The room moved on meanwhile.
      _push();
      return false;
    }
    _forbidden = false;
    _begin(slip);
    _write(slip);
    return true;
  }

  /// Puts [item] on the ballot with this user's vote. A title that is there
  /// already only gets the vote.
  bool suggest(MediaItem item) {
    final id = VoteSlip.normalizeId(item.id);
    final mine = _mine;
    if (id == null || mine == null || !isOpen) return false;
    final known = ballot.any((title) => title.itemId == id);
    if (!known && suggestionsLeft <= 0) return false;
    _items[id] = item;
    _writeChoice(
      suggestions: known ? mine.suggestions : [...mine.suggestions, id],
      votes: {...mine.votes, VoteSlip.titleRef(id)},
    );
    return true;
  }

  /// Takes back this user's suggestion, and their vote with it.
  void withdraw(VoteTitle title) {
    final mine = _mine;
    if (mine == null || !isOpen || !suggested(title)) return;
    _writeChoice(
      suggestions: mine.suggestions.where((id) => id != title.itemId).toList(),
      votes: mine.votes.difference({title.ref}),
    );
  }

  void toggleVote(VoteTitle title) {
    final mine = _mine;
    if (mine == null || !isOpen) return;
    final votes = votedFor(title) ? mine.votes.difference({title.ref}) : {...mine.votes, title.ref};
    _writeChoice(suggestions: mine.suggestions, votes: votes);
  }

  /// Host: counts the votes and returns the winner, drawn among the first
  /// when there are several. Null without any vote.
  VoteTitle? decide() {
    if (!_isHost || !isOpen) return null;
    final leaders = leadersOf(ballot);
    if (leaders.isEmpty) return null;
    final winner = leaders[_random.nextInt(leaders.length)];
    _stage = VoteStage.decided;
    _winner = winner.ref;
    _write(_mine!);
    return winner;
  }

  /// Host: ends the vote without a winner, or puts its result away.
  void cancel() {
    final mine = _mine;
    final room = _room;
    if (!_isHost || mine == null || room == null) return;
    // The word stays up for whoever reads it late.
    _wanted = VoteSlip(round: mine.round, stage: VoteStage.cancelled).encode(VoteSlip.seatOf(room.code, room.me));
    _forget();
    _push();
  }

  // ---------------------------------------------------------------------------
  // What happens around it

  /// [room] changed; null when there is none, or it is watching something.
  void roomChanged(VoteRoom? room) {
    final before = _room;
    _room = room;
    if (room == null || (before != null && (before.code != room.code || before.me != room.me))) {
      if (before != null) _end();
      if (room == null) return _schedule();
    }
    if (before == null) _forbidden = false;
    if (before != null && before.host == room.host && listEquals(before.people, room.people)) return;
    final seats = {for (final person in room.people) VoteSlip.seatOf(room.code, person)};
    _slips.removeWhere((seat, _) => !seats.contains(seat));
    final mine = _mine;
    // Only the host's slip says where the vote stands.
    if (mine != null && before?.host != room.host) _write(mine);
    _schedule();
  }

  /// The app is out of sight: nobody looks at the vote.
  void setPaused(bool paused) {
    if (_paused == paused) return;
    _paused = paused;
    _schedule(now: !paused);
  }

  void dispose() {
    if (_disposed) return;
    _end();
    _disposed = true;
    _timer?.cancel();
  }

  // ---------------------------------------------------------------------------
  // Slips

  String _newRound() {
    const symbols = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
    return [for (var i = 0; i < 4; i++) symbols[_random.nextInt(symbols.length)]].join();
  }

  void _begin(VoteSlip mine) {
    _forget();
    _mine = mine;
    _stage = VoteStage.open;
    _schedule();
  }

  void _forget() {
    _mine = null;
    _stage = null;
    _winner = null;
    _announceWinner = false;
    _slips.clear();
    _order.clear();
    _onChanged();
  }

  void _end() {
    _forget();
    _wanted = null;
    _push();
  }

  void _writeChoice({required List<String> suggestions, required Set<String> votes}) {
    // Votes for titles that are gone would only take up room.
    final refs = {for (final title in ballot) title.ref, for (final id in suggestions) VoteSlip.titleRef(id)};
    _write(VoteSlip(round: _round!, suggestions: suggestions, votes: votes.intersection(refs)));
  }

  /// Makes [slip] this user's, with the vote's stage when they are the host.
  void _write(VoteSlip slip) {
    final room = _room;
    if (room == null) return;
    final mine = VoteSlip(
      round: slip.round,
      stage: _isHost ? _stage : null,
      winner: _isHost ? _winner : null,
      suggestions: slip.suggestions,
      votes: slip.votes,
    );
    _mine = mine;
    _updateBallot();
    _wanted = mine.encode(VoteSlip.seatOf(room.code, room.me));
    _push();
    _onChanged();
  }

  void _push() {
    _pushes++;
    if (!_pushing) unawaited(_pushLatest());
  }

  /// One note at a time, always the latest.
  Future<void> _pushLatest() async {
    _pushing = true;
    var failures = 0;
    try {
      while (_wanted != _posted) {
        final board = _server()?.board;
        if (board == null) return;
        final note = _wanted;
        try {
          await (note == null ? board.clearNote() : board.putNote(note));
          _posted = note;
          failures = 0;
        } on VoteBoardForbidden {
          _refuse();
          return;
        } catch (error) {
          appLogger.d('MovieNight: note not sent', error: error);
          // A note still wanted goes out with the next read that lacks it.
          if (note != null || _disposed || ++failures == 3) return;
          await Future<void>.delayed(votingInterval);
        }
      }
    } finally {
      _pushing = false;
    }
  }

  void _refuse() {
    if (_disposed || _forbidden) return;
    _forbidden = true;
    if (_mine != null) _onNotice(const VoteFailedNotice(forbidden: true));
    _schedule();
  }

  // ---------------------------------------------------------------------------
  // Reading

  /// A host without a vote has nothing to wait for, nor has anyone alone.
  bool get _reads =>
      !_disposed &&
      !_paused &&
      !_forbidden &&
      _room != null &&
      _room!.people.length > 1 &&
      (_mine != null || !_isHost) &&
      _server() != null;

  void _schedule({bool now = false}) {
    _timer?.cancel();
    _timer = null;
    if (_disposed || _paused || _forbidden || _room == null) return;
    if (_mine == null && _isHost) return;
    final wait = _mine == null ? idleInterval : votingInterval;
    _timer = Timer(now ? Duration.zero : wait, () => unawaited(_read()));
  }

  Future<void> _read() async {
    if (_reading) return;
    if (!_reads) return _schedule();
    _reading = true;
    final pushes = _pushes;
    final code = _room!.code;
    try {
      final notes = await _server()!.board.readNotes();
      if (_disposed || _room?.code != code) return;
      _take(notes);
      // This device's connection dropped, and its note with it.
      final wanted = _wanted;
      if (wanted != null && !_pushing && pushes == _pushes && !notes.contains(wanted)) {
        _posted = null;
        _push();
      }
    } on VoteBoardForbidden {
      _refuse();
    } catch (error) {
      appLogger.d('MovieNight: votes not read', error: error);
    } finally {
      _reading = false;
      _schedule();
    }
  }

  void _take(List<String> notes) {
    final room = _room!;
    final mySeat = VoteSlip.seatOf(room.code, room.me);
    final hostSeat = VoteSlip.seatOf(room.code, room.host);
    final seats = {for (final person in room.people) VoteSlip.seatOf(room.code, person)};
    final slips = <String, VoteSlip>{};
    for (final note in notes) {
      final read = VoteSlip.decode(note);
      if (read != null && read.seat != mySeat && seats.contains(read.seat)) slips[read.seat] = read.slip;
    }
    if (!_isHost) _follow(slips[hostSeat]);
    final round = _round;
    if (round == null) return;
    slips.forEach((seat, slip) {
      if (slip.round == round) _slips[seat] = slip;
    });
    _updateBallot();
    _tellWinner();
    _onChanged();
  }

  /// Goes where the host's slip says the vote is.
  void _follow(VoteSlip? host) {
    if (host == null || host.stage == null) return;
    if (host.stage == VoteStage.cancelled) {
      if (host.round == _round) _end();
      return;
    }
    final isNew = host.round != _round;
    if (isNew) {
      _begin(VoteSlip(round: host.round));
      _wanted = null;
      _push();
    }
    final decided = host.stage == VoteStage.decided;
    if (isNew && !decided) _onNotice(const VoteOpenedNotice());
    if (!isNew && decided && _stage == VoteStage.open) _announceWinner = true;
    _stage = host.stage;
    _winner = host.winner;
  }

  /// Says who won once the title is loaded.
  void _tellWinner() {
    final title = winner?.item;
    if (!_announceWinner || title == null) return;
    _announceWinner = false;
    _onNotice(VoteDecidedNotice(title.grandparentTitle ?? title.displayTitle));
  }

  void _updateBallot() {
    final room = _room!;
    final ids = {for (final person in room.people) ...?_slipOf(person)?.suggestions};
    _order.removeWhere((id) => !ids.contains(id));
    for (final id in ids) {
      if (!_order.contains(id)) {
        if (_order.length == VoteSlip.maxTitles) continue;
        _order.add(id);
      }
      if (!_items.containsKey(id)) unawaited(_load(id));
    }
  }

  Future<void> _load(String id) async {
    final server = _server();
    if (server == null || !_loading.add(id)) return;
    try {
      final item = await server.fetchItem(id);
      if (_disposed) return;
      _items[id] = item;
      _tellWinner();
      _onChanged();
    } catch (error) {
      appLogger.d('MovieNight: title not loaded', error: error);
    } finally {
      _loading.remove(id);
    }
  }
}
