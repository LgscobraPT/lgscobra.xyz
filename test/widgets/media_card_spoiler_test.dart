import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/widgets/media_card.dart';
import 'package:plezy/widgets/spoiler_veil.dart';

import '../test_helpers/media_items.dart';
import '../test_helpers/prefs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
  });

  testWidgets('an episode is clear in a row of the home page, and blurred in the list of its series', (tester) async {
    final card = MediaCard(
      item: testMediaItem(
        id: 'ep-14',
        kind: MediaKind.episode,
        title: 'Strong Assault',
        grandparentTitle: 'Sakamoto Days',
        parentIndex: 1,
        index: 14,
        summary: 'Somebody strikes.',
        serverId: 'server_1',
      ),
      viewModeOverride: ViewMode.list,
    );
    Widget page(Widget child) => MaterialApp(
      theme: monoTheme(MonoPalette.dark),
      home: Scaffold(
        body: Center(child: SizedBox(width: 420, child: child)),
      ),
    );

    await tester.pumpWidget(page(card));
    expect(find.text('Somebody strikes.'), findsOneWidget);
    expect(find.byType(SpoilerBlur), findsNothing);

    await tester.pumpWidget(page(EpisodeList(child: card)));
    final story = find.ancestor(of: find.text('Somebody strikes.'), matching: find.byType(SpoilerBlur));
    expect(tester.renderObject<RenderSpoilerBlur>(story).sigma.dx, greaterThan(0));
  });
}
