import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/services/jellyfin_client.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/trailers/title_clip.dart';
import 'package:plezy/trailers/trailer_source.dart';
import 'package:plezy/trailers/trailer_stage.dart';
import 'package:plezy/trailers/trailer_view.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../test_helpers/backend_client_fixtures.dart';
import '../test_helpers/fake_trailer_view.dart';
import '../test_helpers/media_items.dart';
import '../test_helpers/prefs.dart';

const _methods = MethodChannel('com.plezy/mpv_player');
const _events = MethodChannel('com.plezy/mpv_player/events');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<String> sent;
  late List<FakeTrailerView> views;
  late JellyfinClient client;
  late List<Map<String, Object>> localTrailers;
  late String speed;

  setUp(() async {
    localTrailers = [];
    speed = '0';
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
    TvDetectionService.debugSetAppleTVOverride(false);
    views = [];
    TrailerView.debugCreate = () {
      views.add(FakeTrailerView());
      return views.last;
    };
    client = testJellyfinClient(
      httpClient: MockClient(
        (request) async => http.Response(
          jsonEncode(
            request.url.path.endsWith('LocalTrailers')
                ? localTrailers
                : {
                    'Items': [
                      {
                        'Id': request.url.queryParameters['Ids'],
                        'RunTimeTicks': 100 * 60 * 10000000,
                        'MediaSources': [
                          {'Bitrate': 80000000},
                        ],
                      },
                    ],
                  },
          ),
          200,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
    sent = [];
    messenger
      ..setMockMethodCallHandler(_events, (_) async => null)
      ..setMockMethodCallHandler(_methods, (call) async {
        final arguments = call.arguments;
        switch (call.method) {
          case 'initialize':
            return true;
          case 'getProperty':
            return (arguments as Map)['name'] == 'cache-speed' ? speed : '1.7778';
          case 'command':
            final args = (arguments as Map)['args'] as List;
            if (args.first == 'loadfile') {
              sent.add('open ${args[1]}');
              return {'playlistEntryId': 1};
            }
            if (args.first == 'stop') sent.add('stop');
          case 'setProperty':
            if (arguments case {'name': 'start' || 'pause' || 'video-zoom', 'value': final value}) {
              sent.add('${arguments['name']} $value');
            }
        }
        return null;
      });
  });

  tearDown(() {
    messenger
      ..setMockMethodCallHandler(_events, null)
      ..setMockMethodCallHandler(_methods, null);
    TrailerView.debugCreate = null;
    TvDetectionService.debugSetAppleTVOverride(null);
  });

  Future<void> tell(String name, [Map<String, Object>? data]) => messenger.handlePlatformMessage(
    _events.name,
    const StandardMethodCodec().encodeSuccessEnvelope({'type': 'event', 'name': name, 'data': data}),
    (_) {},
  );

  /// Everything between the page and the player: requests, then the engine.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 5));
    }
  }

  Future<void> show(WidgetTester tester, TrailerController controller) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            controller: scroll,
            child: SizedBox(
              height: 400,
              child: TrailerStage(controller: controller, scrollController: scroll, still: const Text('still')),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  double stillOpacity(WidgetTester tester) => tester
      .widget<AnimatedOpacity>(find.ancestor(of: find.text('still'), matching: find.byType(AnimatedOpacity)))
      .opacity;

  /// The player closes when nobody has wanted it for a while.
  Future<void> leave(WidgetTester tester, TrailerController controller) async {
    controller.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 50));
    // Part of its goodbyes happen outside the test's own time.
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await settle(tester);
    }
  }

  List<String> opened() => [
    for (final line in sent)
      if (line.startsWith('open')) line,
  ];

  final film = testMediaItem(id: 'film', title: 'Film', durationMs: 100 * 60 * 1000);
  const trailer = YouTubeTrailer('m8e-FF8MsqU');

  testWidgets('a title page shows a piece of the film without waiting for its trailers', (tester) async {
    TitleClip.debugReset();
    final controller = TrailerController();
    controller.preview(film, client);
    await show(tester, controller);
    await settle(tester);
    expect(sent.where((line) => line.startsWith('open')).single, contains('/Videos/film/stream'));
    expect(sent, contains('start 600.0'), reason: 'a tenth of the way in');
    expect(stillOpacity(tester), 1);

    await tell('playback-restart');
    await settle(tester);
    expect(controller.isPlaying, isTrue);
    expect(controller.isTrailerPlaying, isFalse);
    expect(stillOpacity(tester), 0);

    controller.offer(const [trailer]);
    await tester.pump(const Duration(seconds: 2));
    expect(views, isEmpty, reason: 'the trailer waits for its button');
    expect(controller.canPlay, isTrue);

    await controller.play();
    await tester.pumpAndSettle();
    expect(views.single.scripts, ['trailer.load([{"youtube":"m8e-FF8MsqU"}], false)']);
    expect(controller.clip, isNull);
    await leave(tester, controller);
  });

  testWidgets('the trailer takes over when the film does not play', (tester) async {
    TitleClip.debugReset();
    final controller = TrailerController();
    controller.preview(film, client);
    controller.offer(const [trailer]);
    await show(tester, controller);
    await settle(tester);
    expect(views, isEmpty);

    // No picture in time: a small version is on its way, and so is the trailer.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(opened(), hasLength(2));
    expect(opened().last, allOf(contains('/Videos/film/stream.ts'), contains('StartTimeTicks=6000000000')));
    expect(views.single.scripts, ['trailer.load([{"youtube":"m8e-FF8MsqU"}], true)']);

    views.single.tell('playing');
    await tester.pumpAndSettle();
    expect(controller.clip, isNull);
    expect(controller.isTrailerPlaying, isTrue);
    await leave(tester, controller);
  });

  testWidgets('a film that is too heavy for the connection plays small', (tester) async {
    TitleClip.debugReset();
    speed = '5000000';
    final controller = TrailerController();
    controller.preview(film, client);
    controller.offer(const [trailer]);
    await show(tester, controller);
    await settle(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tell('playback-restart');
    await settle(tester);
    expect(controller.isPlaying, isTrue);
    expect(controller.isTrailerPlaying, isFalse);
    expect(views.single.disposed, isTrue, reason: 'the piece was first');
    controller.stop();
    await tester.pump(const Duration(seconds: 2));

    // The next one like it doesn't wait for what won't come.
    sent.clear();
    final next = TrailerController();
    next.preview(testMediaItem(id: 'next', title: 'Next'), client);
    await show(tester, next);
    await settle(tester);
    expect(opened().single, contains('/Videos/next/stream.ts'));
    controller.dispose();
    await leave(tester, next);
  });

  testWidgets('a film that comes in too slowly to go on plays small right away', (tester) async {
    TitleClip.debugReset();
    speed = '5000000';
    final controller = TrailerController();
    controller.preview(film, client);
    await show(tester, controller);
    await settle(tester);
    await tester.pump(const Duration(seconds: 3));
    await tell('playback-restart');
    await settle(tester);
    expect(controller.isPlaying, isFalse);
    expect(opened().last, contains('/Videos/film/stream.ts'));
    await tell('playback-restart');
    await settle(tester);
    expect(controller.isPlaying, isTrue);
    await leave(tester, controller);
  });

  for (final (what, reason) in const [('does not play', 'error'), ('holds no picture', 'eof')]) {
    testWidgets('a trailer file that $what makes way for the film', (tester) async {
      TitleClip.debugReset();
      localTrailers = [
        {'Id': 'broken'},
      ];
      final controller = TrailerController();
      controller.preview(film, client);
      await show(tester, controller);
      await settle(tester);
      expect(opened().single, contains('/Videos/broken/stream'));

      await tell('end-file', {'reason': reason});
      await settle(tester);
      expect(opened().last, contains('/Videos/film/stream?'));
      await tell('playback-restart');
      await settle(tester);
      expect(controller.isPlaying, isTrue);
      await leave(tester, controller);
    });
  }

  testWidgets('goes on with what the poster was playing', (tester) async {
    TitleClip.debugReset();
    final card = TitleClip(film, client, size: ClipSize.card, muted: true);
    card.start().ignore();
    await settle(tester);
    await tell('playback-restart');
    await settle(tester);
    expect(card.hasPicture.value, isTrue);

    final controller = TrailerController();
    card.stop().ignore();
    controller.preview(film, client);
    await show(tester, controller);
    await settle(tester);
    expect(sent.where((line) => line.startsWith('open')), hasLength(1));
    expect(sent, isNot(contains('stop')));
    expect(sent.lastWhere((line) => line.startsWith('pause')), 'pause no');
    expect(controller.isPlaying, isTrue);

    // A card on the page leaves the big picture alone.
    final other = TitleClip(
      testMediaItem(id: 'other', title: 'Other'),
      client,
      size: ClipSize.card,
      muted: true,
    );
    await other.start();
    expect(other.failed, isTrue);
    expect(controller.isPlaying, isTrue);
    card.dispose();
    other.dispose();
    await leave(tester, controller);
  });

  testWidgets('stays with the still when moving pictures are turned off', (tester) async {
    TitleClip.debugReset();
    await SettingsService.instance.write(SettingsService.autoplayTrailers, false);
    final controller = TrailerController();
    controller.preview(film, client);
    await show(tester, controller);
    await settle(tester);
    expect(sent, isEmpty);
    expect(controller.isPlaying, isFalse);
    controller.dispose();
  });

  test('zooms past the black bars a 16:9 frame may hold', () {
    const window = Size(1920, 894);
    final zoom = math.pow(2, clipZoom(box: window, frameAspect: 16 / 9));
    // The cinema picture in the frame is as tall as the window.
    expect(1920 * zoom / cinemaAspect, closeTo(894, 0.5));
    expect(clipZoom(box: window, frameAspect: 2.39), 0);
    expect(clipZoom(box: window, frameAspect: 4 / 3), 0);
    expect(
      clipZoom(box: const Size(2400, 900), frameAspect: 16 / 9),
      0,
      reason: 'they are outside already',
    );
  });
}
