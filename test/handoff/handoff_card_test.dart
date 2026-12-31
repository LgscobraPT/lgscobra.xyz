import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/handoff/handoff_card.dart';
import 'package:plezy/handoff/handoff_desk.dart';
import 'package:plezy/handoff/spot.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/theme/mono_theme.dart';

import '../test_helpers/media_items.dart';

void main() {
  // Loads it, so that it is there at once later.
  setUpAll(() => LocaleSettings.setLocale(AppLocale.ptPt));
  setUp(() => LocaleSettings.setLocaleSync(AppLocale.en));
  tearDownAll(() => LocaleSettings.setLocaleSync(AppLocale.en));

  Spot spot(SpotState state, {SpotDeviceKind kind = SpotDeviceKind.pc, Duration ago = Duration.zero}) => Spot(
    itemId: 'item-1',
    position: const Duration(hours: 1, minutes: 32, seconds: 8),
    duration: const Duration(hours: 2),
    state: state,
    at: DateTime.now().subtract(ago).millisecondsSinceEpoch,
    began: 1,
    device: SpotDevice(id: 'other', kind: kind),
  );

  Future<List<String>> pump(
    WidgetTester tester,
    HandoffOffer offer, {
    double width = 456,
    double textScale = 1,
    String title = 'Night Train',
    SpotDeviceKind here = SpotDeviceKind.phone,
  }) async {
    final pressed = <String>[];
    tester.view
      ..physicalSize = Size(width, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      TranslationProvider(
        child: InputModeTracker(
          child: MaterialApp(
            theme: monoTheme(MonoPalette.cobra),
            home: MediaQuery(
              data: MediaQueryData(size: Size(width, 800), textScaler: TextScaler.linear(textScale)),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: HandoffCard(
                  offer: offer,
                  item: testMediaItem(
                    backend: MediaBackend.jellyfin,
                    kind: MediaKind.episode,
                    title: 'The one that goes on and on until nobody is left',
                    grandparentTitle: title,
                    parentIndex: 1,
                    index: 10,
                  ),
                  here: here,
                  onTake: () => pressed.add('take'),
                  onDismiss: () => pressed.add('dismiss'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return pressed;
  }

  testWidgets('says where it is, and from when it goes on', (tester) async {
    await pump(tester, HandoffOffer(spot(SpotState.stopped, ago: const Duration(minutes: 12))));
    expect(find.text('You stopped on your PC · 12min ago'), findsOneWidget);
    expect(find.text('Carry on from 1:32:08'), findsOneWidget);

    await pump(tester, HandoffOffer(spot(SpotState.playing)));
    expect(find.text('Playing on your PC'), findsOneWidget);
    // The film goes on over there meanwhile.
    expect(find.textContaining('Carry on from 1:32:'), findsOneWidget);

    await pump(tester, HandoffOffer(spot(SpotState.paused)), here: SpotDeviceKind.pc);
    expect(find.text('Paused on your other PC'), findsOneWidget);

    LocaleSettings.setLocaleSync(AppLocale.ptPt);
    await pump(tester, HandoffOffer(spot(SpotState.stopped, kind: SpotDeviceKind.phone)), here: SpotDeviceKind.tv);
    expect(find.text('Paraste no telemóvel · agora mesmo'), findsOneWidget);
    expect(find.text('Continuar em 1:32:08'), findsOneWidget);
  });

  testWidgets('a film that left here can be brought back', (tester) async {
    await pump(tester, HandoffOffer(spot(SpotState.playing, kind: SpotDeviceKind.tv), leftHere: true));
    expect(find.text('Now on the TV'), findsOneWidget);
    expect(find.text('Bring it back'), findsOneWidget);
    expect(find.text('OK'), findsOneWidget);
  });

  testWidgets('goes on or lets go', (tester) async {
    final pressed = await pump(tester, HandoffOffer(spot(SpotState.stopped)));
    await tester.tap(find.text('Carry on from 1:32:08'));
    await tester.tap(find.text('Not now'));
    expect(pressed, ['take', 'dismiss']);
  });

  for (final locale in const [AppLocale.en, AppLocale.ptPt]) {
    for (final width in const [320.0, 360.0, 456.0]) {
      testWidgets('fits $width wide with large words in ${locale.name}', (tester) async {
        LocaleSettings.setLocaleSync(locale);
        await pump(
          tester,
          HandoffOffer(spot(SpotState.stopped, kind: SpotDeviceKind.phone, ago: const Duration(hours: 11))),
          width: width,
          textScale: 1.6,
          title: 'A very long name for a series that nobody can remember',
        );
        expect(tester.takeException(), isNull);
        expect(tester.getSize(find.byType(HandoffCard)).height, lessThan(330));
      });
    }
  }
}
