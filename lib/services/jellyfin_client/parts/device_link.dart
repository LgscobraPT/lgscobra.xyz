part of '../../jellyfin_client.dart';

/// Notes from one of the account's devices to its others.
///
/// They travel as a remote control command, which the server passes on over
/// the socket of the session it is meant for ([_JellyfinDeviceLinkMethods]
/// only names sessions of this app, as another one would try to obey).
mixin _JellyfinDeviceLinkMethods on _JellyfinClientInternals, _JellyfinViewerMethods implements DeviceLink {
  static const _timeout = Duration(seconds: 6);
  static const _command = 'SendString';
  static const _argument = 'lgscobra';

  @override
  String get ownDeviceId => connection.deviceId;

  static String _plain(Object? id) => '$id'.replaceAll('-', '').toLowerCase();

  Future<Map<String, String>> _otherSessions() async {
    final response = await _http.get('/Sessions', timeout: _timeout);
    throwIfHttpError(response);
    final sessions = response.data;
    return {
      if (sessions is List)
        for (final session in sessions)
          if (session
              case {
                'Id': final String id,
                'UserId': final String userId,
                'DeviceId': final String deviceId,
                'Client': final String client,
              }
              when deviceId != ownDeviceId &&
                  client.startsWith(appClientName) &&
                  _plain(userId) == _plain(connection.userId))
            deviceId: id,
    };
  }

  @override
  Future<Set<String>> otherDevices() async => (await _otherSessions()).keys.toSet();

  @override
  Future<int> tellDevices(Map<String, Object?> note, {String? only}) async {
    final sessions = await _otherSessions();
    final targets = [
      for (final MapEntry(key: deviceId, value: id) in sessions.entries)
        if (only == null || only == deviceId) id,
    ];
    final body = {
      'Name': _command,
      'Arguments': {_argument: jsonEncode(note)},
    };
    await Future.wait([
      for (final id in targets)
        _http.post('/Sessions/${Uri.encodeComponent(id)}/Command', body: body, timeout: _timeout),
    ]);
    return targets.length;
  }

  /// A command from the socket. The server lets anyone command any session and
  /// signs each with who sent it, so only the account's own count.
  void _handleDeviceCommand(Map<String, dynamic> command) {
    if (command case {
      'Name': _command,
      'ControllingUserId': final String sender,
      'Arguments': {_argument: final String note},
    } when _plain(sender) == _plain(connection.userId)) {
      if (tryDecodeJsonFrame(note) case final note?) DeviceNotes().notify(note);
    }
  }
}
