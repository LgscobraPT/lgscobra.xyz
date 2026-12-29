import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/alerts/episode_alerts.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/catalog/catalog_item.dart';
import 'package:plezy/providers/seerr_account_provider.dart';
import 'package:plezy/screens/watchlist/watchlist_screen.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/watchlist/library_titles.dart';
import 'package:plezy/watchlist/request_desk.dart';
import 'package:plezy/watchlist/watchlist.dart';
import 'package:plezy/watchlist/watchlist_entry.dart';
import 'package:provider/provider.dart';

import '../test_helpers/prefs.dart';

/// A server with nothing on it.
class _Server implements LibraryTitlesSource {
  @override
  Future<List<LibraryTitle>> fetchLibraryTitles() async => const [];

  @override
  Future<List<MediaItem>> fetchTitlesById(List<String> ids) async => const [];
}

void main() {
  testWidgets('titles missing on the server offer a request and can be filtered and removed', (tester) async {
    resetSharedPreferencesForTest();
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await SettingsService.getInstance();
    final prefs = (await StorageService.getInstance()).prefs;
    final list = Watchlist(profileId: 'viewer-1', prefs: prefs, store: () => null);
    final account = SeerrAccountProvider();
    final desk = RequestDesk(account: account, list: list, jellyfin: () => null);
    addTearDown(() {
      desk.dispose();
      account.dispose();
      list.dispose();
    });
    list.addAll(const [
      WatchlistEntry(kind: MediaKind.movie, title: 'Dune', year: 2021, ids: CatalogItemIds(tmdb: 1)),
      WatchlistEntry(kind: MediaKind.show, title: 'Frieren', year: 2023, ids: CatalogItemIds(mal: 2), anime: true),
    ]);

    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: list),
            ChangeNotifierProvider.value(value: desk),
            ChangeNotifierProvider(
              create: (_) => EpisodeAlerts(profileId: 'viewer-1', prefs: prefs),
            ),
            Provider(create: (_) => ServerTitles(_Server.new)),
          ],
          child: MaterialApp(theme: monoTheme(MonoPalette.dark), home: const WatchlistScreen()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.textContaining(t.watchlist.notOnServer, findRichText: true), findsOneWidget);
    expect(find.text(t.seerr.request), findsNWidgets(2));

    await tester.ensureVisible(find.text(t.watchlist.anime));
    await tester.pump();
    await tester.tap(find.text(t.watchlist.anime));
    await tester.pump();
    expect(find.text('Dune'), findsNothing);
    expect(find.text('Frieren'), findsOneWidget);

    await tester.tap(find.byTooltip(t.explore.removeFromWatchlist));
    await tester.pump();
    await tester.pump();
    expect(find.text('Frieren'), findsNothing);
    expect(list.entries.single.title, 'Dune');
    await tester.pump(const Duration(seconds: 3));
  });
}
