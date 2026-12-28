import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../connection/connection.dart';
import 'builtin_avatar.dart';
import 'profile.dart';
import 'profile_connection.dart';
import 'profile_connection_registry.dart';
import 'profile_registry.dart';
import 'viewer_history.dart';

@immutable
class _RosterEntry {
  const _RosterEntry({
    required this.name,
    required this.at,
    this.avatar,
    this.pinHash,
    this.createdAt = 0,
    this.deleted = false,
  });

  final String name;
  final String? avatar;
  final String? pinHash;
  final int createdAt;

  /// Epoch milliseconds of the last edit; the newer one wins a merge.
  final int at;
  final bool deleted;

  Map<String, Object?> toJson() => {
    'name': name,
    'avatar': ?avatar,
    'pin': ?pinHash,
    'created': createdAt,
    'at': at,
    if (deleted) 'deleted': true,
  };

  static _RosterEntry? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final name = json['name'];
    final at = json['at'];
    if (name is! String || at is! int) return null;
    return _RosterEntry(
      name: name,
      avatar: json['avatar'] as String?,
      pinHash: json['pin'] as String?,
      createdAt: json['created'] as int? ?? at,
      at: at,
      deleted: json['deleted'] == true,
    );
  }
}

typedef _Roster = Map<String, _RosterEntry>;

/// The email attached to an account. Jellyfin has no field for one.
@immutable
class _AccountEmail {
  const _AccountEmail(this.email, this.at);

  final String email;

  /// Epoch milliseconds of the edit; the newer one wins a merge.
  final int at;

  String encode() => jsonEncode({'email': email, 'at': at});

  static _AccountEmail? decode(String? encoded) {
    if (encoded == null || encoded.isEmpty) return null;
    try {
      return switch (jsonDecode(encoded)) {
        {'email': final String email, 'at': final int at} => _AccountEmail(email, at),
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }
}

/// The people who share one server account: who they are, their pictures and
/// PINs, and the email the PINs hang on.
///
/// Profiles are ordinary local rows. What makes them follow the account is a
/// roster kept on the server ([ViewerStore]) and mirrored on the device, so
/// an edit made out of its reach is sent with the next [sync].
class ViewerProfiles {
  const ViewerProfiles({required this.registry, required this.links, required this.prefs});

  final ProfileRegistry registry;
  final ProfileConnectionRegistry links;
  final SharedPreferencesWithCache prefs;

  static const _rowId = 'viewer-profiles';
  static const _prefsPrefix = 'viewer_roster_';
  static const _emailPrefix = 'viewer_email_';

  /// The profile made at sign-in. Its row id differs between devices.
  static const _mainId = 'main';

  static String _rosterId(Profile profile) => ViewerHistory.isViewer(profile.id) ? profile.id : _mainId;

  Future<Profile> create({
    required JellyfinConnection connection,
    required String name,
    String? avatar,
    String? pinHash,
  }) async {
    final now = DateTime.now();
    final profile = Profile.local(
      id: ViewerHistory.newProfileId(const Uuid().v4()),
      displayName: name,
      avatarThumbUrl: avatar ?? BuiltinAvatar.forName(name).value,
      pinHash: pinHash,
      sortOrder: now.millisecondsSinceEpoch,
      createdAt: now,
    );
    await _insert(profile, connection);
    await _record(connection, profile);
    return profile;
  }

  Future<void> save(Profile profile, {required JellyfinConnection connection}) async {
    await registry.upsert(profile);
    await _record(connection, profile);
  }

  /// The email attached to the account, as far as this device knows.
  String? emailOf(JellyfinConnection connection) => _readEmail(connection)?.email;

  Future<void> setEmail(JellyfinConnection connection, String email) =>
      _writeEmail(connection, _AccountEmail(email, DateTime.now().millisecondsSinceEpoch));

  /// Notes that [profile] is gone, for the account's other devices.
  Future<void> recordRemoval(Profile profile, {required JellyfinConnection connection}) =>
      _record(connection, profile, deleted: true);

  Future<void> _insert(Profile profile, JellyfinConnection connection) async {
    await registry.upsert(profile);
    await links.upsert(
      ProfileConnection(
        profileId: profile.id,
        connectionId: connection.id,
        userToken: connection.accessToken,
        userIdentifier: connection.userId,
        tokenAcquiredAt: DateTime.now(),
      ),
      makeDefault: true,
    );
  }

  Future<void> _record(JellyfinConnection connection, Profile profile, {bool deleted = false}) async {
    final roster = _readDevice(connection)
      ..[_rosterId(profile)] = _RosterEntry(
        name: profile.displayName,
        avatar: deleted ? null : profile.avatarThumbUrl,
        pinHash: deleted ? null : profile.pinHash,
        createdAt: profile.createdAt.millisecondsSinceEpoch,
        at: DateTime.now().millisecondsSinceEpoch,
        deleted: deleted,
      );
    await _writeDevice(connection, roster);
  }

  /// Exchanges edits with the server. Returns the profiles deleted on another
  /// device; removing them here takes their downloads along, which is the
  /// caller's to do.
  Future<List<Profile>> sync(ViewerStore store, JellyfinConnection connection) async {
    final row = await store.readViewerRow(_rowId);
    final remote = _decode(row['profiles']);
    final remoteEmail = _AccountEmail.decode(row['email']);
    // Read after the request, so an edit made meanwhile is not lost.
    final merged = {...remote};
    for (final MapEntry(:key, :value) in _readDevice(connection).entries) {
      if (value.at > (merged[key]?.at ?? -1)) merged[key] = value;
    }
    await _writeDevice(connection, merged);
    var email = _readEmail(connection);
    if (remoteEmail != null && remoteEmail.at >= (email?.at ?? -1)) {
      email = remoteEmail;
      await _writeEmail(connection, remoteEmail);
    }
    final removed = await _apply(merged, connection);
    if (email?.at != remoteEmail?.at || merged.entries.any((e) => e.value.at != remote[e.key]?.at)) {
      await store.writeViewerRow(_rowId, {'profiles': _encode(merged), 'email': ?email?.encode()});
    }
    return removed;
  }

  Future<List<Profile>> _apply(_Roster roster, JellyfinConnection connection) async {
    final linked = {for (final link in await links.listForConnection(connection.id)) link.profileId};
    final here = {
      for (final profile in await registry.list())
        if (linked.contains(profile.id)) _rosterId(profile): profile,
    };
    final removed = <Profile>[];
    for (final MapEntry(key: id, value: entry) in roster.entries) {
      final profile = here[id];
      if (entry.deleted) {
        if (profile != null && id != _mainId) removed.add(profile);
      } else if (profile is LocalProfile) {
        final updated = profile.copyWith(displayName: entry.name, avatarThumbUrl: entry.avatar, pinHash: entry.pinHash);
        if (updated != profile) await registry.upsert(updated);
      } else if (profile == null && ViewerHistory.isViewer(id)) {
        await _insert(
          Profile.local(
            id: id,
            displayName: entry.name,
            avatarThumbUrl: entry.avatar,
            pinHash: entry.pinHash,
            sortOrder: entry.createdAt,
            createdAt: DateTime.fromMillisecondsSinceEpoch(entry.createdAt),
          ),
          connection,
        );
      }
    }
    return removed;
  }

  /// Drops what is kept of the accounts on this device, as on signing out.
  static Future<void> forgetAll(SharedPreferencesWithCache prefs) async {
    for (final key
        in prefs.keys.where((key) => key.startsWith(_prefsPrefix) || key.startsWith(_emailPrefix)).toList()) {
      await prefs.remove(key);
    }
  }

  _Roster _readDevice(JellyfinConnection connection) => _decode(prefs.getString('$_prefsPrefix${connection.id}'));

  Future<void> _writeDevice(JellyfinConnection connection, _Roster roster) =>
      prefs.setString('$_prefsPrefix${connection.id}', _encode(roster));

  _AccountEmail? _readEmail(JellyfinConnection connection) =>
      _AccountEmail.decode(prefs.getString('$_emailPrefix${connection.id}'));

  Future<void> _writeEmail(JellyfinConnection connection, _AccountEmail email) =>
      prefs.setString('$_emailPrefix${connection.id}', email.encode());

  static String _encode(_Roster roster) => jsonEncode({for (final e in roster.entries) e.key: e.value.toJson()});

  static _Roster _decode(String? encoded) {
    if (encoded == null || encoded.isEmpty) return {};
    try {
      final json = jsonDecode(encoded);
      if (json is! Map<String, dynamic>) return {};
      return {for (final MapEntry(:key, :value) in json.entries) key: ?_RosterEntry.fromJson(value)};
    } on FormatException {
      return {};
    }
  }
}
