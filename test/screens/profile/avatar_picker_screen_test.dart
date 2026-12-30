import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/profiles/avatar_cut.dart';
import 'package:plezy/profiles/avatar_gallery.dart';
import 'package:plezy/profiles/builtin_avatar.dart';
import 'package:plezy/profiles/famous_faces.dart';
import 'package:plezy/screens/profile/avatar_picker_screen.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/widgets/focusable_tab_chip.dart';

/// The list of shelves, not one of the shelves in it.
final _page = find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first;

void main() {
  const actor = AvatarChoice(
    name: 'Bryan Cranston',
    value: 'https://media.example/large',
    preview: 'https://media.example/small',
  );

  AvatarGallery gallery({int status = 200}) => AvatarGallery(
    titles: () async => const [
      AvatarTitle(name: 'Breaking Bad', actors: [actor]),
    ],
    client: MockClient(
      (_) async => http.Response(
        jsonEncode({
          'data': {
            'known': {
              'media': [
                {
                  'id': 21,
                  'title': {'english': 'ONE PIECE'},
                  'characters': {
                    'nodes': [
                      for (final (id, name) in const [(40, 'Luffy Monkey'), (62, 'Zoro Roronoa')])
                        {
                          'id': id,
                          'name': {'full': name},
                          'image': {'large': '${AvatarGallery.charactersFrom}large/b$id.png'},
                        },
                    ],
                  },
                },
              ],
            },
          },
        }),
        status,
      ),
    ),
  );

  Future<List<String?>> open(WidgetTester tester, AvatarGallery gallery, {Size size = const Size(1280, 800)}) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final chosen = <String?>[];
    await tester.pumpWidget(
      InputModeTracker(
        child: MaterialApp(
          theme: monoTheme(MonoPalette.cobra),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => chosen.add(
                await Navigator.of(
                  context,
                ).push<String>(MaterialPageRoute(builder: (_) => AvatarPickerScreen(gallery: gallery))),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    return chosen;
  }

  for (final size in const [Size(1280, 800), Size(390, 844)]) {
    testWidgets('a character is chosen from the title it is from, at ${size.width.round()} wide', (tester) async {
      final chosen = await open(tester, gallery(), size: size);
      await tester.scrollUntilVisible(find.text('ONE PIECE'), 200, scrollable: _page);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Zoro Roronoa'));
      await tester.pumpAndSettle();
      expect(chosen, ['${AvatarGallery.charactersFrom}large/b62.png']);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a famous face is kept with its cut', (tester) async {
    final chosen = await open(tester, gallery());
    await tester.tap(find.text('Vito Corleone'));
    await tester.pumpAndSettle();
    final kept = AvatarCut.read(chosen.single!);
    expect(kept.url, startsWith(FamousFaces.from));
    expect(kept.cut, isNotNull);
  });

  testWidgets('an actor is kept in the larger size', (tester) async {
    final chosen = await open(tester, gallery());
    await tester.tap(find.text(t.profiles.photoActors));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bryan Cranston'));
    await tester.pumpAndSettle();
    expect(chosen, [actor.value]);
  });

  testWidgets('the drawings are there when nothing can be loaded', (tester) async {
    final chosen = await open(tester, gallery(status: 503));
    await tester.tap(find.text(t.profiles.photoDrawings));
    await tester.pumpAndSettle();
    expect(find.text(t.profiles.photoHeroes), findsOneWidget);
    await tester.tap(find.byType(BuiltinAvatarImage).first);
    await tester.pumpAndSettle();
    expect(chosen, [BuiltinAvatar.ninja.value]);
  });

  testWidgets('the arrow keys go from the sections to the pictures', (tester) async {
    final chosen = await open(tester, gallery());
    tester.widget<FocusableTabChip>(find.byType(FocusableTabChip).first).focusNode!.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text(t.profiles.photoHeroes), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(BuiltinAvatar.of(.heroes).map((avatar) => avatar.value), contains(chosen.single));
  });
}
