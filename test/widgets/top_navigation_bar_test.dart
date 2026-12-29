import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/alerts/episode_alerts.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/navigation/navigation_tabs.dart';
import 'package:plezy/profiles/active_profile_provider.dart';
import 'package:plezy/providers/hidden_libraries_provider.dart';
import 'package:plezy/providers/libraries_provider.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/watch_together/providers/watch_together_provider.dart';
import 'package:plezy/widgets/language_switch.dart';
import 'package:plezy/widgets/top_navigation_bar.dart';
import 'package:provider/provider.dart';

import '../test_helpers/prefs.dart';

class _Profiles extends ChangeNotifier implements ActiveProfileProvider {
  @override
  dynamic noSuchMethod(Invocation invocation) => switch (invocation.memberName) {
    #profiles => const <Never>[],
    _ => null,
  };
}

class _Alerts extends ChangeNotifier implements EpisodeAlerts {
  @override
  int get unseen => 3;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MediaLibrary _library(String title) => MediaLibrary(
  id: title,
  backend: MediaBackend.jellyfin,
  title: title,
  kind: MediaKind.movie,
  serverId: ServerId('s'),
  serverName: 'S',
);

void main() {
  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.en);
    resetSharedPreferencesForTest();
  });

  Future<List<String>> pumpBar(WidgetTester tester, double width, {bool offline = false, EpisodeAlerts? alerts}) async {
    tester.view
      ..physicalSize = Size(width, 700)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final libraries = LibrariesProvider();
    final hidden = HiddenLibrariesProvider();
    final party = WatchTogetherProvider();
    final profiles = _Profiles();
    addTearDown(libraries.dispose);
    addTearDown(hidden.dispose);
    addTearDown(party.dispose);
    addTearDown(profiles.dispose);
    await hidden.ensureInitialized();
    await libraries.updateLibraryOrder([_library('Anime'), _library('Films'), _library('Series')]);
    final picked = <String>[];
    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: libraries),
            ChangeNotifierProvider.value(value: hidden),
            ChangeNotifierProvider.value(value: party),
            ChangeNotifierProvider<ActiveProfileProvider>.value(value: profiles),
            ChangeNotifierProvider<EpisodeAlerts?>.value(value: alerts),
          ],
          child: MaterialApp(
            theme: monoTheme(MonoPalette.cobra),
            home: Scaffold(
              body: Align(
                alignment: Alignment.topCenter,
                child: TopNavigationBar(
                  tabs: NavigationTab.getVisibleTabs(isOffline: offline),
                  selectedTab: offline ? NavigationTabId.downloads : NavigationTabId.discover,
                  selectedLibraryKey: null,
                  scrolled: ValueNotifier(false),
                  onDestinationSelected: (tab) => picked.add(tab.name),
                  onLibrarySelected: picked.add,
                  onNavigateToContent: () {},
                  onRefresh: () {},
                  isOffline: offline,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    return picked;
  }

  testWidgets('a wide window names every place and needs no menu', (tester) async {
    await pumpBar(tester, 1900);
    for (final name in ['Home', 'Anime', 'Films', 'Series', 'Watchlist', 'Downloads']) {
      expect(find.text(name).hitTestable(), findsOneWidget, reason: name);
    }
    expect(find.byTooltip('More'), findsNothing);
  });

  for (final width in [420.0, 700.0, 960.0, 1100.0]) {
    testWidgets('every place can be reached at $width wide', (tester) async {
      final picked = await pumpBar(tester, width);
      expect(find.byType(LanguageSwitch).hitTestable(), findsOneWidget);
      const places = ['Home', 'Anime', 'Films', 'Series', 'Downloads'];
      bool pressable(String name) => find.text(name).hitTestable().evaluate().isNotEmpty;
      final inBar = places.where(pressable).toSet();
      expect(inBar, isNot(contains('Downloads')));
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect({...inBar, ...places.where(pressable)}, places.toSet());
      await tester.tap(find.text('Downloads'));
      await tester.pumpAndSettle();
      expect(picked, ['downloads']);
    });
  }

  testWidgets('going to the bar lands on Home, not on the language switch before it', (tester) async {
    final picked = await pumpBar(tester, 1900);
    tester.state<TopNavigationBarState>(find.byType(TopNavigationBar)).focusHomeItem();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(picked, ['discover']);
    expect(LocaleSettings.currentLocale, AppLocale.en);
  });

  testWidgets('the number of new episodes shows once, also with the watchlist in the menu', (tester) async {
    final alerts = _Alerts();
    addTearDown(alerts.dispose);
    await pumpBar(tester, 1900, alerts: alerts);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('Watchlist'), findsOneWidget);

    await pumpBar(tester, 700, alerts: alerts);
    expect(find.text('Watchlist'), findsNothing);
    expect(find.descendant(of: find.byTooltip('More'), matching: find.text('3')), findsOneWidget);
  });

  testWidgets('without a server the bar offers no libraries', (tester) async {
    await pumpBar(tester, 1280, offline: true);
    expect(find.text('Downloads'), findsOneWidget);
    expect(find.text('Films'), findsNothing);
    expect(find.byTooltip('More'), findsNothing);
  });
}
