import 'dart:async';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/badges/badge_case.dart';
import 'package:plezy/badges/badge_kind.dart';
import 'package:plezy/badges/badge_pin.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/people/people.dart';
import 'package:plezy/people/people_board.dart';
import 'package:plezy/profiles/active_profile_binder.dart';
import 'package:plezy/profiles/active_profile_provider.dart';
import 'package:plezy/profiles/profile.dart';
import 'package:plezy/profiles/profile_avatar.dart';
import 'package:plezy/profiles/profile_connection.dart';
import 'package:plezy/screens/badges/badges_screen.dart';
import 'package:plezy/screens/people/owner_tag.dart';
import 'package:plezy/screens/people/people_screen.dart';
import 'package:plezy/screens/people/person_face.dart';
import 'package:plezy/screens/profile/pin_screen.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/widgets/overlay_sheet.dart';
import 'package:plezy/widgets/profile_menu.dart';
import 'package:provider/provider.dart';

import '../test_helpers/people_fakes.dart';
import '../test_helpers/prefs.dart';

/// Switches at once, or once [release] completes.
class _Profiles extends ChangeNotifier implements ActiveProfileProvider {
  _Profiles(this.profiles) : active = profiles.firstOrNull;

  @override
  final List<Profile> profiles;

  @override
  Profile? active;

  bool succeeds = true;
  Completer<void>? release;

  @override
  String? get activeId => active?.id;

  @override
  Map<String, List<ProfileConnection>> get connectionsByProfile => const {};

  @override
  String? avatarUrlFor(String profileId) => null;

  @override
  int beginIdentityMutationRequest() => 1;

  @override
  bool isIdentityMutationRequestCurrent(int generation) => true;

  @override
  void finishIdentityMutationRequest(int generation) {}

  @override
  int get identityMutationGeneration => 1;

  @override
  int get committedIdentityGeneration => 1;

  @override
  Future<bool> activate(Profile profile, {String? pin}) async {
    if (!succeeds) return false;
    active = profile;
    notifyListeners();
    return true;
  }

  @override
  Future<bool> awaitBindingSettle() async {
    await release?.future;
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Binder implements ActiveProfileBinder {
  @override
  void markUserInitiatedActivation(String profileId) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Profile _profile(String name, {String? pin}) => Profile.local(
  id: name,
  displayName: name,
  pinHash: pin == null ? null : computePinHash(pin),
  createdAt: DateTime(2026),
);

/// Where something keeps turning, so that nothing ever settles.
Future<void> _frames(WidgetTester tester, int tenths) async {
  for (var i = 0; i < tenths; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// One clear pixel.
final _clearPixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

void main() {
  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.en);
    resetSharedPreferencesForTest();
  });

  Future<List<String>> pumpButton(
    WidgetTester tester,
    _Profiles profiles, {
    Size size = const Size(1280, 800),
    bool onComputer = true,
    double textScale = 1,
    double zoom = 1,
    BadgeCase? badges,
    PeopleBoard? people,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    addTearDown(profiles.dispose);
    final done = <String>[];
    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<ActiveProfileProvider>.value(value: profiles),
            Provider<ActiveProfileBinder>.value(value: _Binder()),
            Provider<AppDatabase>.value(value: database),
            if (badges != null) ChangeNotifierProvider<BadgeCase>.value(value: badges),
            if (people != null) ChangeNotifierProvider<PeopleBoard>.value(value: people),
          ],
          child: InputModeTracker(
            child: MaterialApp(
              theme: monoTheme(MonoPalette.cobra),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(size: size / zoom, textScaler: TextScaler.linear(textScale)),
                child: FittedBox(
                  child: SizedBox.fromSize(size: size / zoom, child: child),
                ),
              ),
              home: Scaffold(
                body: Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(0, 10, 12, 0),
                    child: ProfileMenuButton(
                      focusNode: FocusNode(debugLabel: 'picture'),
                      onSettings: () => done.add('settings'),
                      onRefresh: onComputer ? () => done.add('refresh') : null,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return done;
  }

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.byType(ProfileMenuButton));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  final card = find.text('Manage');
  Finder pictureOf(String name) =>
      find.byWidgetPredicate((widget) => widget is ProfileAvatar && widget.profile?.displayName == name);

  testWidgets('grows out of the picture and folds back into it', (tester) async {
    await pumpButton(tester, _Profiles([_profile('Ana'), _profile('Rui')]));
    final inBar = tester.getRect(pictureOf('Ana'));
    await tester.tap(find.byType(ProfileMenuButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    final leaving = tester.getRect(pictureOf('Ana').last);
    expect((leaving.center - inBar.center).distance, lessThan(3));
    expect(OverlaySheetController.openSheetCount.value, 1);

    await tester.pumpAndSettle();
    expect(tester.getRect(pictureOf('Ana').last).width, greaterThan(2 * inBar.width));
    for (final name in ['Rui', 'Add', 'Year in review', 'Settings', 'Refresh', 'Fullscreen', 'Log out']) {
      expect(find.text(name).hitTestable(), findsOneWidget, reason: name);
    }

    await tester.tapAt(const Offset(100, 700));
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(OverlaySheetController.openSheetCount.value, 0);
  });

  testWidgets('loads the other pictures before the card opens', (tester) async {
    final photo = ProfileAvatar.encodePhoto(_clearPixel);
    final rui = Profile.local(id: 'Rui', displayName: 'Rui', avatarThumbUrl: photo, createdAt: DateTime(2026));
    await pumpButton(tester, _Profiles([_profile('Ana'), rui]));
    await tester.pump();
    expect(imageCache.statusForKey(ProfileAvatar.ownPhoto(photo)!).tracked, isTrue);
    expect(find.text('Rui'), findsNothing);
  });

  testWidgets('starts at the picture on a television, which enlarges the app', (tester) async {
    await pumpButton(tester, _Profiles([_profile('Ana'), _profile('Rui')]), size: const Size(1920, 1080), zoom: 2);
    final inBar = tester.getCenter(pictureOf('Ana'));
    await tester.tap(find.byType(ProfileMenuButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect((tester.getCenter(pictureOf('Ana').last) - inBar).distance, lessThan(3));
    await tester.pumpAndSettle();
  });

  for (final (size, textScale) in const [(Size(1280, 800), 1.0), (Size(340, 700), 1.4)]) {
    testWidgets('shows the latest badges on the way to all of them at $size', (tester) async {
      final badges = BadgeCase(profileId: 'Ana', prefs: (await StorageService.getInstance()).prefs, store: () => null);
      addTearDown(badges.dispose);
      badges.awardAll([
        for (final (day, kind) in BadgeKind.values.take(9).indexed)
          (kind: kind, at: DateTime(2026, 3, 1 + day), title: null),
      ]);
      await pumpButton(
        tester,
        _Profiles([_profile('Ana'), _profile('Rui')]),
        size: size,
        textScale: textScale,
        badges: badges,
      );
      // The server hears of what was earned a little later.
      await tester.pump(const Duration(seconds: 6));
      await open(tester);
      final pins = tester.widgetList<BadgePin>(find.byType(BadgePin)).map((pin) => pin.kind).toSet();
      expect(pins, BadgeKind.values.take(9).toList().reversed.take(6).toSet());
      await tester.tap(find.text('9 of 18'));
      await tester.pumpAndSettle();
      expect(find.byType(BadgesScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('nothing moves when a key is touched after the mouse', (tester) async {
    await pumpButton(
      tester,
      _Profiles([
        for (final name in ['Ana', 'Rui', 'Zé', 'Kids', 'Nuno']) _profile(name),
      ]),
    );
    await open(tester);
    final names = ['Rui', 'Add', 'Settings', 'Log out'];
    final before = [for (final name in names) tester.getCenter(find.text(name))];
    expect(before[1].dy, before[0].dy, reason: 'four faces and Add share a row');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect([for (final name in names) tester.getCenter(find.text(name))], before);
  });

  testWidgets('a place closes the card and is opened once', (tester) async {
    final done = await pumpButton(tester, _Profiles([_profile('Ana')]));
    await open(tester);
    await tester.tap(find.text('Refresh'));
    await tester.tap(find.text('Refresh'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(done, ['refresh']);
    expect(card, findsNothing);

    await open(tester);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(done, ['refresh', 'settings']);
  });

  for (final ready in [true, false]) {
    testWidgets(ready ? 'shows who is watching, on the way to everyone' : 'keeps quiet where there are no profiles', (
      tester,
    ) async {
      final source = FakePeopleSource()
        ..people = ready
            ? const [
                Person(
                  id: 'a',
                  name: 'Ana',
                  isMe: true,
                  isOwner: true,
                  now: NowWatching(itemId: 'e1'),
                ),
                Person(
                  id: 'r',
                  name: 'Rita',
                  now: NowWatching(itemId: 'e1'),
                ),
                Person(id: 'd', name: 'Duarte'),
              ]
            : null;
      final board = PeopleBoard(profileId: 'Ana', source: () => source, store: () => null);
      await board.refresh();
      await pumpButton(tester, _Profiles([_profile('Ana')]), people: board);
      await open(tester);
      expect(find.text(t.people.profile), ready ? findsOneWidget : findsNothing);
      expect(find.byType(OwnerTag), ready ? findsOneWidget : findsNothing);
      if (ready) {
        expect(find.byType(PersonFace), findsOneWidget);
        await tester.tap(find.text(t.people.title));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(PeopleScreen), findsOneWidget);
      } else {
        expect(find.text(t.people.title), findsNothing);
      }
      await tester.pumpWidget(const SizedBox());
      board.dispose();
    });
  }

  testWidgets('on a phone the actions of the bar are not repeated', (tester) async {
    await pumpButton(tester, _Profiles([_profile('Ana')]), size: const Size(390, 844), onComputer: false);
    await open(tester);
    expect(find.text('Refresh'), findsNothing);
    expect(find.text('Fullscreen'), findsNothing);
    expect(find.text('Log out').hitTestable(), findsOneWidget);
  });

  testWidgets('a face takes the main place, waits for the switch and closes', (tester) async {
    final profiles = _Profiles([_profile('Ana'), _profile('Rui'), _profile('Zé')])..release = Completer<void>();
    await pumpButton(tester, profiles);
    await open(tester);
    final main = tester.getRect(pictureOf('Ana').last);
    await tester.tap(find.text('Rui'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(profiles.activeId, 'Rui');
    expect(tester.getRect(pictureOf('Rui').last), main);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    // Nothing else can be started meanwhile, not even leaving.
    await tester.tap(find.text('Zé'), warnIfMissed: false);
    await tester.tapAt(const Offset(100, 700));
    await tester.pump(const Duration(seconds: 1));
    expect(card, findsOneWidget);

    profiles.release!.complete();
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(profiles.activeId, 'Rui');
  });

  testWidgets('the friends of the profile one leaves go away while the card waits', (tester) async {
    final source = FakePeopleSource()..people = const [Person(id: 'a', name: 'Ana', isMe: true, isOwner: true)];
    final board = PeopleBoard(profileId: 'Ana', source: () => source, store: () => null);
    await board.refresh();
    final profiles = _Profiles([_profile('Ana'), _profile('Rui')])..release = Completer<void>();
    await pumpButton(tester, profiles, people: board);
    await open(tester);
    expect(find.byType(OwnerTag), findsOneWidget);
    await tester.tap(find.text('Rui'));
    await _frames(tester, 10);
    // The session of the new profile opens underneath, with a board of its own.
    board.dispose();
    profiles.notifyListeners();
    await _frames(tester, 10);
    expect(tester.takeException(), isNull);
    expect(find.byType(OwnerTag), findsNothing);
    profiles.release!.complete();
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('backing out of the PIN leaves the card as it was', (tester) async {
    final profiles = _Profiles([_profile('Ana'), _profile('Rui', pin: '1234')]);
    await pumpButton(tester, profiles);
    await open(tester);
    await tester.tap(find.text('Rui'));
    await _frames(tester, 12);
    expect(find.byType(PinScreen), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    expect(profiles.activeId, 'Ana');
    expect(card.hitTestable(), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('a switch that fails closes the card so that its message shows', (tester) async {
    final profiles = _Profiles([_profile('Ana'), _profile('Rui')])..succeeds = false;
    await pumpButton(tester, profiles);
    await open(tester);
    await tester.tap(find.text('Rui'));
    await _frames(tester, 20);
    expect(card, findsNothing);
    expect(find.textContaining('Rui').hitTestable(), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('the language changes on the card, which stays open', (tester) async {
    await tester.runAsync(() async {
      SettingsService.resetForTesting();
      await SettingsService.getInstance();
      await AppLocale.ptPt.build();
    });
    await pumpButton(tester, _Profiles([_profile('Ana')]));
    await open(tester);
    expect(find.text('Log out'), findsOneWidget);
    await tester.tap(find.text('Português'));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.pumpAndSettle();
    expect(LocaleSettings.currentLocale, AppLocale.ptPt);
    expect(find.text('Log out'), findsNothing);
    expect(find.text(t.common.logout).hitTestable(), findsOneWidget);
    expect(find.text(t.profiles.manage).hitTestable(), findsOneWidget);
  });

  testWidgets('logging out asks first, on the card itself', (tester) async {
    await pumpButton(tester, _Profiles([_profile('Ana')]));
    await open(tester);
    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();
    expect(find.text(t.messages.logoutConfirm).hitTestable(), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text(t.messages.logoutConfirm), findsNothing);
    expect(find.text('Log out').hitTestable(), findsOneWidget);
  });

  testWidgets('works from the keyboard alone', (tester) async {
    final done = await pumpButton(tester, _Profiles([_profile('Ana'), _profile('Rui')]));
    tester.widget<ProfileMenuButton>(find.byType(ProfileMenuButton)).focusNode!.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Rui');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Add');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Year in review');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'picture');

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    for (final key in [LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.enter]) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }
    expect(done, ['settings']);
  });

  final crowd = [
    _profile('Maria Leonor de Albuquerque e Castro'),
    for (final name in ['Rui', 'Avó Luísa', 'Convidados', 'Tiago', 'Zé', 'Kids', 'Leonor', 'Nuno', 'Inês'])
      _profile(name),
  ];
  for (final (size, scale) in const [
    (Size(320, 568), 1.0),
    (Size(360, 780), 1.4),
    (Size(844, 390), 1.0),
    (Size(420, 500), 1.0),
    (Size(1920, 1080), 1.3),
  ]) {
    for (final locale in [AppLocale.en, AppLocale.ptPt]) {
      testWidgets('fits $size at text size $scale in ${locale.languageTag}', (tester) async {
        await tester.runAsync(() => LocaleSettings.setLocale(locale));
        final badges = BadgeCase(
          profileId: 'Ana',
          prefs: (await StorageService.getInstance()).prefs,
          store: () => null,
        );
        addTearDown(badges.dispose);
        await pumpButton(
          tester,
          _Profiles(crowd),
          size: size,
          textScale: scale,
          onComputer: size.width > 400,
          badges: badges,
        );
        await open(tester);
        final logout = find.text(t.common.logout);
        await tester.ensureVisible(logout);
        await tester.pumpAndSettle();
        await tester.tap(logout);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final question = tester.getRect(find.text(t.messages.logoutConfirm));
        expect((Offset.zero & size).contains(question.center), isTrue);
      });
    }
  }
}
