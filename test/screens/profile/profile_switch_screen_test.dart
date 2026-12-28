import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/connection/connection.dart';
import 'package:plezy/connection/connection_registry.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/focus/focusable_wrapper.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/profiles/active_profile_provider.dart';
import 'package:plezy/profiles/plex_home_service.dart';
import 'package:plezy/profiles/profile.dart';
import 'package:plezy/profiles/profile_avatar.dart';
import 'package:plezy/profiles/profile_connection.dart';
import 'package:plezy/profiles/profile_connection_registry.dart';
import 'package:plezy/profiles/profile_registry.dart';
import 'package:plezy/screens/profile/pin_screen.dart';
import 'package:plezy/screens/profile/profile_editor_screen.dart';
import 'package:plezy/screens/profile/profile_switch_screen.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/prefs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    resetSharedPreferencesForTest();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  testWidgets('orders profiles by recent usage from storage', (tester) async {
    await _pumpPicker(
      tester,
      profiles: [
        Profile.local(id: 'local-owner', displayName: 'Owner', createdAt: DateTime(2026, 1, 1)),
        Profile.local(id: 'local-kids', displayName: 'Kids', createdAt: DateTime(2026, 1, 2)),
      ],
      connections: const [],
      lastUsedAt: {'local-kids': DateTime(2026, 1, 3)},
    );

    expect(tester.getCenter(find.text('Kids')).dx, lessThan(tester.getCenter(find.text('Owner')).dx));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('passes derived Jellyfin avatar URLs only to linked profile tiles', (tester) async {
    final linkedProfile = Profile.local(id: 'local-linked', displayName: 'Linked', createdAt: DateTime(2026, 1, 1));
    final unlinkedProfile = Profile.local(
      id: 'local-unlinked',
      displayName: 'Unlinked',
      createdAt: DateTime(2026, 1, 2),
    );
    final jellyfin = JellyfinConnection(
      id: 'jf-machine/jf-user',
      baseUrl: 'https://jellyfin.example',
      serverName: 'Jellyfin',
      serverMachineId: 'jf-machine',
      userId: 'jf-user',
      userName: 'Linked',
      accessToken: 'secret-token',
      deviceId: 'device-1',
      primaryImageTag: 'primary-tag',
      createdAt: DateTime(2025, 12, 1),
    );
    final link = ProfileConnection(
      profileId: linkedProfile.id,
      connectionId: jellyfin.id,
      userIdentifier: jellyfin.userId,
    );
    await _pumpPicker(
      tester,
      profiles: [linkedProfile, unlinkedProfile],
      connections: [jellyfin],
      profileConnections: [link],
    );

    final linkedAvatar = tester.widget<ProfileAvatar>(
      find.byWidgetPredicate((widget) => widget is ProfileAvatar && widget.profile?.id == linkedProfile.id),
    );
    final unlinkedAvatar = tester.widget<ProfileAvatar>(
      find.byWidgetPredicate((widget) => widget is ProfileAvatar && widget.profile?.id == unlinkedProfile.id),
    );
    expect(linkedAvatar.avatarUrl, isNotNull);
    expect(
      linkedAvatar.avatarUrl,
      'https://jellyfin.example/Users/jf-user/Images/Primary?tag=primary-tag&maxWidth=240&maxHeight=240',
    );
    expect(unlinkedAvatar.avatarUrl, isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('paints the recency order on the first frame that shows profiles', (tester) async {
    await _pumpPicker(
      tester,
      profiles: [
        Profile.local(id: 'local-owner', displayName: 'Owner', createdAt: DateTime(2026, 1, 1)),
        Profile.local(id: 'local-kids', displayName: 'Kids', createdAt: DateTime(2026, 1, 2)),
      ],
      connections: const [],
      lastUsedAt: {'local-kids': DateTime(2026, 1, 3)},
      settle: false,
    );

    // Frame-by-frame, not pumpAndSettle: the regression was an intermediate
    // order that only existed for one frame, which a settled assertion cannot
    // see (#1792).
    final paintedOrders = <String>[];
    for (var frame = 0; frame < 6; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      final order = _visibleProfileNames(tester);
      if (order.isNotEmpty) paintedOrders.add(order.join(','));
    }

    expect(paintedOrders, isNotEmpty, reason: 'the picker never painted a profile');
    expect(paintedOrders.toSet(), {'Kids,Owner'}, reason: 'the recency sort must not arrive a frame late');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ProfileTile:local-kids');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('keeps the focused tile highlighted when the list re-sorts after first paint', (tester) async {
    TvDetectionService.debugSetAppleTVOverride(true);
    PlatformDetector.debugSetIsDesktopOSOverride(false);
    addTearDown(() {
      TvDetectionService.debugSetAppleTVOverride(null);
      PlatformDetector.debugSetIsDesktopOSOverride(null);
    });

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final owner = Profile.local(id: 'local-owner', displayName: 'Owner', createdAt: DateTime(2026, 1, 1));
    final kids = Profile.local(id: 'local-kids', displayName: 'Kids', createdAt: DateTime(2026, 1, 2));
    final profiles = _MutableProfileRegistry(db, [owner, kids]);
    final connections = _FakeConnectionRegistry(db);
    final profileConnections = _FakeProfileConnectionRegistry(db);
    final storage = await StorageService.getInstance();
    final plexHome = _NoTimerPlexHomeService(
      connections: connections,
      profileConnections: profileConnections,
      storage: storage,
      plexHomeUserFetcher: (_) async => const [],
    );
    final activeProfile = ActiveProfileProvider(
      registry: profiles,
      plexHome: plexHome,
      connections: connections,
      profileConnections: profileConnections,
      storage: storage,
    );
    addTearDown(() async {
      activeProfile.dispose();
      await plexHome.dispose();
      await profiles.close();
      await db.close();
    });

    await activeProfile.initialize();
    await tester.pumpWidget(
      InputModeTracker(
        child: TranslationProvider(
          child: MultiProvider(
            providers: [
              Provider<StorageService>.value(value: storage),
              Provider<ProfileRegistry>.value(value: profiles),
              Provider<ProfileConnectionRegistry>.value(value: profileConnections),
              Provider<ConnectionRegistry>.value(value: connections),
              Provider<PlexHomeService>.value(value: plexHome),
              ChangeNotifierProvider<ActiveProfileProvider>.value(value: activeProfile),
            ],
            child: MaterialApp(theme: monoTheme(MonoPalette.dark), home: const ProfileSwitchScreen()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(_visibleProfileNames(tester), ['Owner', 'Kids']);
    final focused = FocusManager.instance.primaryFocus;
    expect(focused?.debugLabel, 'ProfileTile:local-owner');
    expect(_tileIsHighlighted(tester, 'Owner'), isTrue, reason: 'the focused tile starts highlighted');

    // A refreshed profile source can re-sort the list after first paint. The
    // tile must move with its focus node instead of the node being rebound to
    // whatever profile now occupies its index.
    profiles.emit([
      owner,
      Profile.local(
        id: 'local-kids',
        displayName: 'Kids',
        createdAt: DateTime(2026, 1, 2),
        lastUsedAt: DateTime(2026, 1, 3),
      ),
    ]);
    await tester.pumpAndSettle();

    expect(_visibleProfileNames(tester), ['Kids', 'Owner'], reason: 'the emission should have re-sorted the list');
    expect(FocusManager.instance.primaryFocus, same(focused), reason: 'the reorder must not move focus off the tile');
    expect(_tileIsHighlighted(tester, 'Owner'), isTrue, reason: 'the focused tile must still draw focus chrome');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('a picture opens its editor in manage mode', (tester) async {
    await _pumpPicker(
      tester,
      profiles: [Profile.local(id: 'local-owner', displayName: 'Owner', createdAt: DateTime(2026, 1, 1))],
    );

    expect(find.text(t.profiles.whoIsWatching), findsOneWidget);
    await tester.tap(find.text(t.profiles.manageProfiles));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Owner'));
    await _pumpBounded(tester);

    expect(find.byType(PinScreen), findsNothing);
    expect(find.text(t.profiles.editProfile), findsOneWidget);
    await _close(tester);
  });

  testWidgets('the last tile opens the editor for a new profile', (tester) async {
    await _pumpPicker(
      tester,
      profiles: [Profile.local(id: 'local-owner', displayName: 'Owner', createdAt: DateTime(2026, 1, 1))],
    );

    await tester.tap(find.text(t.profiles.addProfile));
    await _pumpBounded(tester);

    expect(find.byType(ProfileEditorScreen), findsOneWidget);
    expect(tester.widget<ProfileEditorScreen>(find.byType(ProfileEditorScreen)).profile, isNull);
    await _close(tester);
  });

  final kids = Profile.local(
    id: 'local-kids',
    displayName: 'Kids',
    pinHash: computePinHash('1234'),
    createdAt: DateTime(2026, 1, 2),
  );

  testWidgets('editing a protected profile takes its PIN', (tester) async {
    await _pumpPicker(
      tester,
      profiles: [
        Profile.local(id: 'local-owner', displayName: 'Owner', createdAt: DateTime(2026, 1, 1)),
        kids,
      ],
      activeProfileId: 'local-owner',
    );
    await tester.tap(find.text(t.profiles.manageProfiles));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Kids'));
    await _pumpBounded(tester);
    expect(find.byType(PinScreen), findsOneWidget);
    expect(find.text(t.profiles.forgotPin), findsOneWidget);

    await tester.typePin('9999');
    await _pumpBounded(tester);
    expect(find.text(t.profiles.incorrectPinTryAgain), findsOneWidget);
    expect(find.byType(ProfileEditorScreen), findsNothing);

    await tester.typePin('1234');
    await _pumpBounded(tester);
    expect(find.byType(ProfileEditorScreen), findsOneWidget);
    await _close(tester);
  });

  testWidgets('the active profile skips its PIN only once the app is open', (tester) async {
    for (final requireSelection in [false, true]) {
      await _pumpPicker(tester, profiles: [kids], activeProfileId: 'local-kids', requireSelection: requireSelection);
      await tester.tap(find.text(t.profiles.manageProfiles));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kids'));
      await _pumpBounded(tester);

      expect(find.byType(PinScreen), requireSelection ? findsOneWidget : findsNothing);
      expect(find.byType(ProfileEditorScreen), requireSelection ? findsNothing : findsOneWidget);
      await _close(tester);
    }
  });
}

extension on WidgetTester {
  Future<void> typePin(String pin) async {
    for (final digit in pin.split('')) {
      await tap(find.text(digit));
      await pump();
    }
  }
}

/// Three bounded pumps covering a dialog/route transition without requiring
/// quiescence: a focused text field's cursor blink keeps scheduling frames, so
/// [WidgetTester.pumpAndSettle] would hang until the test timeout.
Future<void> _pumpBounded(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 100));
}

/// Boots the picker over a fixed profile/connection set.
Future<void> _pumpPicker(
  WidgetTester tester, {
  required List<Profile> profiles,
  List<Connection> connections = const [],
  List<ProfileConnection> profileConnections = const [],
  bool requireSelection = false,
  String? activeProfileId,
  Map<String, DateTime> lastUsedAt = const {},
  bool settle = true,
}) async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final profileRegistry = _FakeProfileRegistry(db, profiles);
  final connectionRegistry = _FakeConnectionRegistry(db, connections);
  final profileConnectionRegistry = _FakeProfileConnectionRegistry(db, profileConnections);
  final storage = await StorageService.getInstance();
  if (activeProfileId != null) {
    await storage.setActiveProfileId(activeProfileId);
  }
  for (final entry in lastUsedAt.entries) {
    await storage.markProfileUsed(entry.key, entry.value);
  }
  final plexHome = _NoTimerPlexHomeService(
    connections: connectionRegistry,
    profileConnections: profileConnectionRegistry,
    storage: storage,
    plexHomeUserFetcher: (_) async => const [],
  );
  final activeProfile = ActiveProfileProvider(
    registry: profileRegistry,
    plexHome: plexHome,
    connections: connectionRegistry,
    profileConnections: profileConnectionRegistry,
    storage: storage,
  );
  addTearDown(() async {
    activeProfile.dispose();
    await plexHome.dispose();
    await db.close();
  });
  // Boot initializes the provider before the picker is reachable; mirror that.
  await activeProfile.initialize();
  await tester.pumpWidget(
    TranslationProvider(
      child: MultiProvider(
        providers: [
          Provider<StorageService>.value(value: storage),
          Provider<ProfileRegistry>.value(value: profileRegistry),
          Provider<ProfileConnectionRegistry>.value(value: profileConnectionRegistry),
          Provider<ConnectionRegistry>.value(value: connectionRegistry),
          Provider<PlexHomeService>.value(value: plexHome),
          ChangeNotifierProvider<ActiveProfileProvider>.value(value: activeProfile),
        ],
        child: MaterialApp(
          theme: monoTheme(MonoPalette.dark),
          home: ProfileSwitchScreen(requireSelection: requireSelection),
        ),
      ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

/// Tile labels in painted order. Only the two names the reorder tests seed are
/// considered, so surrounding chrome text cannot pollute the sequence.
List<String> _visibleProfileNames(WidgetTester tester) {
  return tester
      .widgetList<Text>(find.byType(Text))
      .map((text) => text.data)
      .where((label) => label == 'Owner' || label == 'Kids')
      .cast<String>()
      .toList();
}

/// Whether the tile showing [name] draws its focus border.
///
/// [FocusableWrapper] paints an opaque border only while it believes it holds
/// focus, so this catches the state where primary focus is correct but the
/// wrapper's chrome was reset by a rebuilt element.
bool _tileIsHighlighted(WidgetTester tester, String name) {
  final wrapper = find.ancestor(of: find.text(name), matching: find.byType(FocusableWrapper));
  final containers = tester.widgetList<AnimatedContainer>(
    find.descendant(of: wrapper, matching: find.byType(AnimatedContainer)),
  );
  return containers.any((container) {
    final decoration = container.decoration as BoxDecoration?;
    final border = decoration?.border?.top;
    final fill = decoration?.color;
    return (border != null && border.style != BorderStyle.none && border.color.a > 0) || (fill != null && fill.a > 0);
  });
}

class _FakeProfileRegistry extends ProfileRegistry {
  final List<Profile> _profiles;

  _FakeProfileRegistry(super.db, this._profiles);

  @override
  Stream<List<Profile>> watchProfiles() => Stream.value(_profiles);

  @override
  Future<List<Profile>> list() async => _profiles;
}

/// Profile registry whose stream keeps emitting, so a test can re-sort the
/// list after first paint the way a refreshed profile source does.
class _MutableProfileRegistry extends ProfileRegistry {
  _MutableProfileRegistry(super.db, this._profiles);

  List<Profile> _profiles;
  final StreamController<List<Profile>> _controller = StreamController<List<Profile>>.broadcast();

  @override
  Stream<List<Profile>> watchProfiles() async* {
    yield _profiles;
    yield* _controller.stream;
  }

  @override
  Future<List<Profile>> list() async => _profiles;

  void emit(List<Profile> profiles) {
    _profiles = profiles;
    _controller.add(profiles);
  }

  Future<void> close() => _controller.close();
}

class _FakeConnectionRegistry extends ConnectionRegistry {
  final List<Connection> _connections;

  _FakeConnectionRegistry(super.db, [this._connections = const []]);

  @override
  Stream<List<Connection>> watchConnections() => Stream.value(_connections);

  @override
  Future<List<Connection>> list() async => _connections;

  @override
  Future<Connection?> get(String id) async => _connections.where((conn) => conn.id == id).firstOrNull;
}

class _FakeProfileConnectionRegistry extends ProfileConnectionRegistry {
  final List<ProfileConnection> _profileConnections;

  _FakeProfileConnectionRegistry(super.db, [this._profileConnections = const []]);

  @override
  Stream<List<ProfileConnection>> watchAll() => Stream.value(_profileConnections);
}

/// Real [PlexHomeService] cache/refresh behavior, minus `start()`'s periodic
/// refresh timer: `ActiveProfileProvider.initialize` starts the service, and
/// a pending `Timer.periodic` trips `testWidgets`' end-of-test invariant.
/// Tests seed the cache explicitly through [PlexHomeService.refresh].
class _NoTimerPlexHomeService extends PlexHomeService {
  _NoTimerPlexHomeService({
    required super.connections,
    required super.profileConnections,
    required super.storage,
    super.plexHomeUserFetcher,
  });

  @override
  Future<void> start() async {}
}
