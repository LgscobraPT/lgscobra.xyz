import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/connection/connection.dart';
import 'package:plezy/profiles/profile.dart';
import 'package:plezy/profiles/profile_connection.dart';
import 'package:plezy/profiles/viewer_history.dart';
import 'package:plezy/profiles/viewer_profiles.dart';
import 'package:plezy/services/base_shared_preferences_service.dart';

import '../test_helpers/backend_client_fixtures.dart';
import '../test_helpers/prefs.dart';
import '../test_helpers/profile_stack.dart';
import '../test_helpers/viewer_store.dart';

/// One device signed in to the account: its own database, its own prefs key.
class _Device {
  _Device(this.stack, this.viewers, this.account, this.main);

  final ProfileStack stack;
  final ViewerProfiles viewers;
  final JellyfinConnection account;
  final Profile main;

  static Future<_Device> signIn(String name) async {
    final stack = await ProfileStack.create(withStorage: false);
    addTearDown(stack.dispose);
    // Devices share the test's preferences, so each gets its own account key.
    final account = testJellyfinConnection(id: 'srv-1/user-1@$name');
    final main = Profile.local(id: 'local-$name', displayName: 'ana', createdAt: DateTime(2026));
    await stack.connections.upsert(account);
    await stack.profiles.upsert(main);
    await stack.profileConnections.upsert(
      ProfileConnection(profileId: main.id, connectionId: account.id, userToken: 'token', userIdentifier: 'user-1'),
    );
    final viewers = ViewerProfiles(
      registry: stack.profiles,
      links: stack.profileConnections,
      prefs: await BaseSharedPreferencesService.sharedCache(),
    );
    return _Device(stack, viewers, account, main);
  }

  Future<List<Profile>> sync(MemoryViewerStore server) => viewers.sync(server, account);
  Future<Map<String, Profile>> byName() async => {for (final p in await stack.profiles.list()) p.displayName: p};
}

void main() {
  setUp(resetSharedPreferencesForTest);

  test('a new profile watches with the same account, and reaches the other devices', () async {
    final server = MemoryViewerStore();
    final phone = await _Device.signIn('phone');
    final pc = await _Device.signIn('pc');

    final sofia = await phone.viewers.create(connection: phone.account, name: 'Sofia', pinHash: computePinHash('1234'));
    expect(ViewerHistory.isViewer(sofia.id), isTrue);
    expect((await phone.stack.profileConnections.listForProfile(sofia.id)).single.connectionId, phone.account.id);
    await phone.sync(server);
    await pc.sync(server);

    final there = (await pc.byName())['Sofia']!;
    expect(there.id, sofia.id);
    expect(there.avatarThumbUrl, sofia.avatarThumbUrl);
    expect(verifyPin('1234', there.pinHash!), isTrue);
    expect((await pc.stack.profileConnections.listForProfile(sofia.id)).single.connectionId, pc.account.id);
  });

  test("the account's first profile is one person, whatever its id on each device", () async {
    final server = MemoryViewerStore();
    final phone = await _Device.signIn('phone');
    final pc = await _Device.signIn('pc');

    await phone.viewers.save(phone.main.copyWith(displayName: 'Ana'), connection: phone.account);
    await phone.sync(server);
    await pc.sync(server);

    final profiles = await pc.stack.profiles.list();
    expect(profiles.single.id, 'local-pc');
    expect(profiles.single.displayName, 'Ana');
  });

  test('the later of two edits stands, on both', () async {
    final server = MemoryViewerStore();
    final phone = await _Device.signIn('phone');
    final pc = await _Device.signIn('pc');
    final viewer = await phone.viewers.create(connection: phone.account, name: 'First');
    await phone.sync(server);
    await pc.sync(server);

    await Future<void>.delayed(const Duration(milliseconds: 2));
    await phone.viewers.save(
      (await phone.byName())['First']!.copyWith(displayName: 'Older'),
      connection: phone.account,
    );
    await Future<void>.delayed(const Duration(milliseconds: 2));
    await pc.viewers.save((await pc.byName())['First']!.copyWith(displayName: 'Newer'), connection: pc.account);
    await pc.sync(server);
    await phone.sync(server);

    expect((await phone.byName())['Newer']?.id, viewer.id);
    expect((await pc.byName())['Newer']?.id, viewer.id);
  });

  test('a deleted profile is handed back for removal and not brought back', () async {
    final server = MemoryViewerStore();
    final phone = await _Device.signIn('phone');
    final pc = await _Device.signIn('pc');
    final viewer = await phone.viewers.create(connection: phone.account, name: 'Gone');
    await phone.sync(server);
    await pc.sync(server);

    await Future<void>.delayed(const Duration(milliseconds: 2));
    await phone.viewers.recordRemoval(viewer, connection: phone.account);
    await phone.stack.profiles.remove(viewer.id);
    await phone.sync(server);

    expect((await pc.sync(server)).map((p) => p.id), [viewer.id]);
    await pc.stack.profiles.remove(viewer.id);
    expect(await pc.sync(server), isEmpty);
    expect((await pc.byName()).keys, isNot(contains('Gone')));
  });

  test('the email of the account reaches its other devices, and the later one stands', () async {
    final server = MemoryViewerStore();
    final phone = await _Device.signIn('phone');
    final pc = await _Device.signIn('pc');
    expect(phone.viewers.emailOf(phone.account), isNull);

    await phone.viewers.setEmail(phone.account, 'ana@example.com');
    await phone.sync(server);
    await pc.sync(server);
    expect(pc.viewers.emailOf(pc.account), 'ana@example.com');

    await Future<void>.delayed(const Duration(milliseconds: 2));
    await pc.viewers.setEmail(pc.account, 'ana@example.org');
    await pc.sync(server);
    await phone.sync(server);
    expect(phone.viewers.emailOf(phone.account), 'ana@example.org');

    await ViewerProfiles.forgetAll(phone.viewers.prefs);
    expect(phone.viewers.emailOf(phone.account), isNull);
  });

  test('writes to the server only when something changed', () async {
    final server = MemoryViewerStore();
    final phone = await _Device.signIn('phone');
    await phone.sync(server);
    expect(server.writes, 0);
    await phone.viewers.create(connection: phone.account, name: 'Sofia');
    await phone.sync(server);
    await phone.sync(server);
    expect(server.writes, 1);
  });
}
