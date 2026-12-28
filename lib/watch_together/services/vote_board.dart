/// Short notes that everyone signed in to the same server can read, one per
/// device. A note is gone once its device clears it or loses its connection.
abstract interface class VoteBoard {
  /// Every device's note, this one's included.
  Future<List<String>> readNotes();

  /// Puts up [note] in place of this device's last one: at most
  /// [maxNoteLength] characters.
  Future<void> putNote(String note);

  /// Takes this device's note down.
  Future<void> clearNote();

  static const int maxNoteLength = 200;
}

/// The server does not let this account use its board.
class VoteBoardForbidden implements Exception {
  const VoteBoardForbidden();
}
