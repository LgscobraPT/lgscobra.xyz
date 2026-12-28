import 'package:plezy/media/media_item.dart';
import 'package:plezy/watch_together/services/movie_night.dart';
import 'package:plezy/watch_together/services/vote_board.dart';

/// The notes of one server, by device, and its titles.
class FakeVoteServer {
  FakeVoteServer({this.titles = const []});

  final List<MediaItem> titles;
  final Map<String, String> notes = {};
  bool forbidden = false;
  bool offline = false;

  VoteServer device(String name) => (board: _Device(this, name), fetchItem: _fetch);

  Future<MediaItem?> _fetch(String id) async => titles.where((title) => title.id == id).firstOrNull;
}

class _Device implements VoteBoard {
  _Device(this.server, this.name);

  final FakeVoteServer server;
  final String name;

  Future<void> _reach() async {
    if (server.forbidden) throw const VoteBoardForbidden();
    if (server.offline) throw StateError('offline');
  }

  @override
  Future<List<String>> readNotes() async {
    await _reach();
    return server.notes.values.toList();
  }

  @override
  Future<void> putNote(String note) async {
    if (note.length > VoteBoard.maxNoteLength) throw ArgumentError.value(note, 'note', 'too long');
    await _reach();
    server.notes[name] = note;
  }

  @override
  Future<void> clearNote() async {
    await _reach();
    server.notes.remove(name);
  }
}
