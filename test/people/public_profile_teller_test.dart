import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/handoff/handoff_desk.dart';
import 'package:plezy/handoff/spot.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/people/people.dart';
import 'package:plezy/people/people_board.dart';
import 'package:plezy/people/public_profile_teller.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/snackbar_helper.dart';
import 'package:provider/provider.dart';

import '../test_helpers/people_fakes.dart';
import '../test_helpers/prefs.dart';
import '../test_helpers/viewer_store.dart';

void main() {
  late PeopleBoard board;
  late _Desk desk;

  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    resetSharedPreferencesForTest();
    await SettingsService.getInstance();
    final source = FakePeopleSource()..people = const [Person(id: 'a', name: 'Alex', isMe: true)];
    final store = MemoryViewerStore();
    board = PeopleBoard(profileId: 'local-main', source: () => source, store: () => store);
    desk = _Desk();
  });

  Future<void> show(WidgetTester tester) => tester.pumpWidget(
    TranslationProvider(
      child: MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: board),
          ChangeNotifierProvider<HandoffDesk?>.value(value: desk),
        ],
        child: MaterialApp(
          scaffoldMessengerKey: rootScaffoldMessengerKey,
          home: const PublicProfileTeller(child: Scaffold()),
        ),
      ),
    ),
  );

  Future<void> ask(WidgetTester tester) async {
    await board.refresh();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    board.dispose();
    await tester.pump(const Duration(seconds: 10));
  }

  testWidgets('tells a profile once that others can see it', (tester) async {
    await show(tester);
    expect(find.text(t.people.noticeShort), findsNothing);
    await ask(tester);
    expect(find.text(t.people.noticeShort), findsOneWidget);
    await tester.pump(const Duration(seconds: 9));
    await tester.pump(const Duration(seconds: 1));
    await ask(tester);
    expect(find.text(t.people.noticeShort), findsNothing);
    await close(tester);
  });

  testWidgets('waits while there is a film to go on with', (tester) async {
    desk.offer = const HandoffOffer(
      Spot(
        itemId: 'f1',
        position: Duration(minutes: 20),
        duration: Duration(minutes: 90),
        state: SpotState.stopped,
        at: 0,
        began: 0,
        device: SpotDevice(id: 'pc', kind: SpotDeviceKind.pc),
      ),
    );
    await show(tester);
    await ask(tester);
    expect(find.text(t.people.noticeShort), findsNothing, reason: 'it would cover the buttons');
    desk.offer = null;
    await ask(tester);
    expect(find.text(t.people.noticeShort), findsOneWidget);
    await close(tester);
  });
}

class _Desk extends ChangeNotifier implements HandoffDesk {
  @override
  HandoffOffer? offer;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
