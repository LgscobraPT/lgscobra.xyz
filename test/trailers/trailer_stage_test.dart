import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/trailers/trailer_source.dart';
import 'package:plezy/trailers/trailer_stage.dart';
import 'package:plezy/trailers/trailer_view.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../test_helpers/fake_trailer_view.dart';
import '../test_helpers/prefs.dart';
import 'package:plezy/navigation/profile_navigation_scope.dart';

void main() {
  late List<FakeTrailerView> views;

  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
    TvDetectionService.debugSetAppleTVOverride(false);
    views = [];
    TrailerView.debugCreate = () {
      views.add(FakeTrailerView());
      return views.last;
    };
  });

  tearDown(() {
    TrailerView.debugCreate = null;
    TvDetectionService.debugSetAppleTVOverride(null);
  });

  const trailer = YouTubeTrailer('m8e-FF8MsqU');

  Future<ScrollController> show(WidgetTester tester, TrailerController controller) async {
    final scroll = ScrollController();
    final routes = RouteObserver<PageRoute<dynamic>>();
    addTearDown(scroll.dispose);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      ProfileNavigationScope(
        navigatorKey: GlobalKey<NavigatorState>(),
        routeObserver: routes,
        mainScaffoldMessengerKey: GlobalKey<ScaffoldMessengerState>(),
        child: MaterialApp(
          navigatorObservers: [routes],
          home: Scaffold(
            body: SingleChildScrollView(
              controller: scroll,
              child: Column(
                children: [
                  SizedBox(
                    height: 400,
                    child: TrailerStage(controller: controller, scrollController: scroll, still: const Text('still')),
                  ),
                  const SizedBox(height: 2000),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return scroll;
  }

  double stillOpacity(WidgetTester tester) => tester
      .widget<AnimatedOpacity>(find.ancestor(of: find.text('still'), matching: find.byType(AnimatedOpacity)))
      .opacity;

  testWidgets('starts by itself without sound, and shows once it plays', (tester) async {
    final controller = TrailerController();
    await show(tester, controller);
    controller.offer(const [trailer]);
    await tester.pump(const Duration(milliseconds: 100));
    expect(views, isEmpty);

    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(views.single.scripts, ['trailer.load([{"youtube":"m8e-FF8MsqU"}], true)']);
    expect(stillOpacity(tester), 1);

    views.single.tell('playing');
    await tester.pumpAndSettle();
    expect(stillOpacity(tester), 0);

    controller.toggleSound();
    expect(views.single.scripts.last, 'trailer.sound(true)');

    views.single.tell('ended');
    await tester.pumpAndSettle();
    expect(stillOpacity(tester), 1);
    expect(find.byKey(const Key('trailer')), findsNothing);
    expect(views.single.disposed, isTrue);
    expect(controller.canPlay, isTrue);
  });

  testWidgets('keeps the still picture up while the trailer is black', (tester) async {
    final controller = TrailerController();
    await show(tester, controller);
    controller.offer(const [trailer]);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    final view = views.single..picture = false;
    view.tell('playing');
    await tester.pump(const Duration(seconds: 3));
    expect(stillOpacity(tester), 1);
    expect(controller.isPlaying, isFalse);
    expect(view.scripts, hasLength(1), reason: 'nothing is heard before it is seen');

    view.picture = true;
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(stillOpacity(tester), 0);
    expect(view.scripts.last, 'trailer.show()');

    // A short black passage belongs to the trailer.
    view.picture = false;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(controller.isPlaying, isTrue);
    view.picture = true;
    await tester.pump(const Duration(milliseconds: 500));
    expect(view.scripts.last, 'trailer.show()');
    controller.stop();
    await tester.pump(const Duration(milliseconds: 500));
  });

  testWidgets('goes on to the next trailer when one stays black', (tester) async {
    final controller = TrailerController();
    await show(tester, controller);
    controller.offer(const [trailer], search: () async => const [YouTubeTrailer('aqz-KE-bpKQ')]);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    final view = views.single..picture = false;
    view.tell('playing');
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(view.scripts.last, 'trailer.skip("black picture")');
    expect(stillOpacity(tester), 1);

    // The page has no more of its own.
    view.tell('failed');
    await tester.pumpAndSettle();
    expect(view.scripts.last, 'trailer.load([{"youtube":"aqz-KE-bpKQ"}], true)');

    view
      ..picture = true
      ..tell('playing');
    await tester.pump();
    await tester.pump();
    expect(controller.isPlaying, isTrue);

    // Gone black for good in the middle.
    view.picture = false;
    for (var i = 0; i < 14; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(view.scripts.last, 'trailer.skip("black picture")');
    expect(controller.isPlaying, isFalse);
    view.tell('failed');
    await tester.pumpAndSettle();
    expect(view.disposed, isTrue);
  });

  test('tells a black picture from one with something in it', () {
    ByteData picture(int lit, {int light = 200}) {
      final pixels = ByteData(64 * 18 * 4);
      for (var i = 0; i < lit; i++) {
        pixels.setUint8(i * 4 + 1, light);
      }
      return pixels;
    }

    expect(showsSomething(picture(0)), isFalse);
    expect(showsSomething(picture(64 * 18, light: 16)), isFalse, reason: 'black as video often has it');
    expect(showsSomething(picture(10)), isFalse, reason: 'a logo in a corner');
    expect(showsSomething(picture(60)), isTrue);
  });

  testWidgets('waits for the button when starting by itself is turned off', (tester) async {
    await SettingsService.instance.write(SettingsService.autoplayTrailers, false);
    final controller = TrailerController();
    await show(tester, controller);
    controller.offer(const [trailer]);
    await tester.pump(const Duration(seconds: 2));
    expect(views, isEmpty);

    unawaited(controller.play());
    await tester.pumpAndSettle();
    expect(views.single.scripts, ['trailer.load([{"youtube":"m8e-FF8MsqU"}], false)']);
  });

  testWidgets('looks for another trailer when the first does not play', (tester) async {
    var unavailable = 0;
    final controller = TrailerController(onUnavailable: () => unavailable++);
    await show(tester, controller);
    controller.offer(const [trailer], search: () async => const [trailer, YouTubeTrailer('aqz-KE-bpKQ')]);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    views.single.tell('failed');
    await tester.pumpAndSettle();
    expect(views.single.scripts.last, 'trailer.load([{"youtube":"aqz-KE-bpKQ"}], true)');

    views.single.tell('failed');
    await tester.pumpAndSettle();
    expect(controller.canPlay, isFalse);
    expect(views.single.disposed, isTrue);
    expect(unavailable, 0, reason: 'nobody asked for it');
  });

  testWidgets('pauses while scrolled away', (tester) async {
    final controller = TrailerController();
    final scroll = await show(tester, controller);
    controller.offer(const [trailer]);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    views.single.tell('playing');
    await tester.pumpAndSettle();

    scroll.jumpTo(350);
    await tester.pumpAndSettle();
    expect(views.single.scripts.last, 'trailer.pause()');
    expect(controller.isPlaying, isFalse);

    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    expect(views.single.scripts.last, 'trailer.play()');
  });

  testWidgets('stops for the page of the film itself', (tester) async {
    final controller = TrailerController();
    await show(tester, controller);
    controller.offer(const [trailer]);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(controller.isActive, isTrue);

    unawaited(
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .push(MaterialPageRoute<void>(builder: (_) => const SizedBox())),
    );
    await tester.pumpAndSettle();
    expect(controller.isActive, isFalse);
    expect(views.single.disposed, isTrue);
  });

  testWidgets('a second page takes the trailer over', (tester) async {
    final first = TrailerController();
    await show(tester, first);
    first.offer(const [trailer]);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(first.isActive, isTrue);

    final second = TrailerController();
    addTearDown(second.dispose);
    second.offer(const [trailer]);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(first.isActive, isFalse);
    expect(second.isActive, isTrue);
    expect(views.first.disposed, isTrue);
  });
}
