part of '../../jellyfin_client.dart';

/// Notes between the devices of a server, for the movie night vote.
///
/// A note is the name of a SyncPlay group that only its own device is in.
/// Those groups are the one thing any account may put up for all others to
/// read without leaving a trace: the server keeps them in memory, replaces a
/// device's group in one step, and drops it with the device's connection.
mixin _JellyfinVoteBoardMethods on _JellyfinClientInternals implements VoteBoard {
  static const _timeout = Duration(seconds: 8);

  @override
  Future<List<String>> readNotes() async {
    final response = await _http.get('/SyncPlay/List', timeout: _timeout);
    _throwIfNoBoard(response);
    final groups = response.data;
    return [
      if (groups is List)
        for (final group in groups)
          if (group case {'GroupName': final String name}) name,
    ];
  }

  @override
  Future<void> putNote(String note) async {
    _throwIfNoBoard(await _http.post('/SyncPlay/New', body: {'GroupName': note}, timeout: _timeout));
  }

  @override
  Future<void> clearNote() async {
    final response = await _http.post('/SyncPlay/Leave', timeout: _timeout);
    // Forbidden is how the server answers a device that is in no group.
    if (response.statusCode != 403) throwIfHttpError(response);
  }

  void _throwIfNoBoard(MediaServerResponse response) {
    if (response.statusCode == 403) throw const VoteBoardForbidden();
    throwIfHttpError(response);
  }
}
