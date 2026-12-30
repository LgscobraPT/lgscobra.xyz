import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/widgets/video_controls/sheets/player_card_parts.dart';

import '../test_helpers/theme.dart';

void main() {
  Future<void> pump(WidgetTester tester, double width, Widget child) => tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: const [testMonoTokens]),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, child: child),
        ),
      ),
    ),
  );

  const pair = PlayerCardPair(
    startLabel: 'Audio',
    endLabel: 'Subtitles',
    start: Text('Japanese'),
    end: Text('Portuguese'),
    endFirst: true,
  );

  testWidgets('two lists stand side by side where there is room', (tester) async {
    await pump(tester, 680, pair);

    expect(find.text('Japanese'), findsOneWidget);
    expect(find.text('Portuguese'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Japanese')).dy, tester.getTopLeft(find.text('Portuguese')).dy);
  });

  testWidgets('and share the room behind tabs where there is not', (tester) async {
    await pump(tester, 360, pair);
    expect(find.text('Japanese'), findsNothing);
    expect(find.text('Portuguese'), findsOneWidget);

    await tester.tap(find.text('Audio'));
    await tester.pumpAndSettle();
    expect(find.text('Japanese'), findsOneWidget);
    expect(find.text('Portuguese'), findsNothing);
  });

  testWidgets('tiles on one line are as tall as each other', (tester) async {
    PlayerCardTile tile(String label) => PlayerCardTile(icon: Symbols.timer_rounded, label: label, onTap: () {});
    await pump(
      tester,
      340,
      PlayerCardGrid(children: [tile('A name that is long enough for two lines'), tile('Short'), tile('Alone')]),
    );

    final tiles = find.byType(PlayerCardTile);
    expect(tester.getSize(tiles.at(0)), tester.getSize(tiles.at(1)));
    expect(tester.getSize(tiles.at(2)).width, 340);
  });

  testWidgets('a stepper stops at the end of its range', (tester) async {
    var more = 0;
    await pump(
      tester,
      300,
      PlayerCardStepper(label: 'Size', value: '50%', onLess: null, onMore: () => more++, onReset: null),
    );

    await tester.tap(find.byIcon(Symbols.remove_rounded));
    await tester.tap(find.text('50%'));
    await tester.tap(find.byIcon(Symbols.add_rounded));
    expect(more, 1);
  });
}
