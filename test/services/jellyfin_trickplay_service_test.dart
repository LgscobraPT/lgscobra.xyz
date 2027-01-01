import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/connection/connection.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/services/jellyfin_client.dart';
import 'package:plezy/services/jellyfin_trickplay_service.dart';
import 'package:plezy/services/scrub_preview_source.dart';
import 'package:plezy/utils/device_identity.dart';

import '../test_helpers/backend_client_fixtures.dart';

JellyfinConnection _conn() => testJellyfinConnection(
  userName: 'edde',
  accessToken: 'tok-abc',
  deviceId: 'dev-xyz',
  createdAt: DateTime.fromMillisecondsSinceEpoch(0),
);

TrickplayInfo _info({
  int width = 320,
  int height = 180,
  int tileWidth = 10,
  int tileHeight = 10,
  int thumbnailCount = 250,
  int interval = 1000,
  int bandwidth = 0,
}) => TrickplayInfo(
  width: width,
  height: height,
  tileWidth: tileWidth,
  tileHeight: tileHeight,
  thumbnailCount: thumbnailCount,
  interval: interval,
  bandwidth: bandwidth,
);

/// Keeps tests off path_provider / the image disk cache.
Future<Uint8List> _fakeSheet(String _, String _) async => Uint8List(1);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Pin device identity so JellyfinClient.create doesn't resolve the host
  // machine's name.
  setUpAll(() => DeviceIdentityService.debugOverride(const DeviceIdentity(platform: 'Test')));
  tearDownAll(() => DeviceIdentityService.debugOverride(null));

  group('JellyfinTrickplayService.create — width selection', () {
    late JellyfinClient client;

    setUp(() async {
      client = await JellyfinClient.create(_conn());
    });

    tearDown(() => client.close());

    test('returns null on empty manifest', () {
      final svc = JellyfinTrickplayService.create(
        client: client,
        itemId: 'item-1',
        mediaSourceId: null,
        manifest: const {},
        fetchSheet: _fakeSheet,
      );
      expect(svc, isNull);
    });

    test('picks the smallest width that fills the preview', () {
      final svc = JellyfinTrickplayService.create(
        client: client,
        itemId: 'item-1',
        mediaSourceId: null,
        manifest: {160: _info(width: 160), 320: _info(width: 320), 640: _info(width: 640)},
        fetchSheet: _fakeSheet,
      );
      expect(svc, isNotNull);
      // Indirectly: at t=0 the tile crop's width matches the chosen tile width.
      expect(svc!.tileLocationFor(Duration.zero)?.sourceTileSize.width, 320);
    });

    test('falls back to largest available when nothing meets the target', () {
      final svc = JellyfinTrickplayService.create(
        client: client,
        itemId: 'item-1',
        mediaSourceId: null,
        manifest: {80: _info(width: 80), 120: _info(width: 120)},
        fetchSheet: _fakeSheet,
      );
      expect(svc, isNotNull);
      expect(svc!.tileLocationFor(Duration.zero)?.sourceTileSize.width, 120);
    });
  });

  group('JellyfinTrickplayService.tileLocationFor — index math', () {
    late JellyfinClient client;
    // 250 thumbnails, 1s apart, 10×10 tiles per sheet ⇒ 3 sheets.
    // sheet 0: indices 0..99
    // sheet 1: indices 100..199 (full)
    // sheet 2: indices 200..249 (last sheet, padded to a full 10x10 grid)

    setUp(() async {
      client = await JellyfinClient.create(_conn());
    });

    tearDown(() => client.close());

    JellyfinTrickplayService make({String? sourceId, int width = 320}) {
      return JellyfinTrickplayService.create(
        client: client,
        itemId: 'item-1',
        mediaSourceId: sourceId,
        manifest: {width: _info(width: width)},
        fetchSheet: _fakeSheet,
      )!;
    }

    test('t=0 maps to sheet 0, tile (0,0)', () {
      final loc = make().tileLocationFor(Duration.zero)!;
      expect(loc.sheetIndex, 0);
      expect(loc.tileColumn, 0);
      expect(loc.tileRow, 0);
    });

    test('t=99s maps to sheet 0, tile (9,9) — last tile in sheet 0', () {
      final loc = make().tileLocationFor(const Duration(seconds: 99))!;
      expect(loc.sheetIndex, 0);
      expect(loc.tileColumn, 9);
      expect(loc.tileRow, 9);
    });

    test('t=100s rolls into sheet 1, tile (0,0)', () {
      final loc = make().tileLocationFor(const Duration(seconds: 100))!;
      expect(loc.sheetIndex, 1);
      expect(loc.tileColumn, 0);
      expect(loc.tileRow, 0);
      // Sheet 1 is full ⇒ 10 cols × 10 rows.
      expect(loc.sheetColumns, 10);
      expect(loc.sheetRows, 10);
    });

    test('t=249s lands at the last tile of the last (partial) sheet', () {
      // index 249 ⇒ sheet 2, tile-in-sheet 49, col=9, row=4
      final loc = make().tileLocationFor(const Duration(seconds: 249))!;
      expect(loc.sheetIndex, 2);
      expect(loc.tileColumn, 9);
      expect(loc.tileRow, 4);
      // Jellyfin pads the final tile image to the full configured grid, so
      // the renderer must keep full sheet geometry even for partial sheets.
      expect(loc.sheetColumns, 10);
      expect(loc.sheetRows, 10);
    });

    test('clamps past the end to the last available thumbnail', () {
      final loc = make().tileLocationFor(const Duration(seconds: 10000))!;
      expect(loc.sheetIndex, 2);
      expect(loc.tileColumn, 9);
      expect(loc.tileRow, 4);
    });

    test('isAvailable is true while there are thumbnails', () {
      expect(make().isAvailable, isTrue);
    });

    test('dispose flips isAvailable to false and frames to null', () {
      final svc = make();
      svc.dispose();
      expect(svc.isAvailable, isFalse);
      expect(svc.tileLocationFor(Duration.zero), isNull);
      expect(svc.getFrame(Duration.zero), isNull);
    });
  });

  group('JellyfinTrickplayService — padded last sheet sizing', () {
    late JellyfinClient client;

    setUp(() async {
      client = await JellyfinClient.create(_conn());
    });

    tearDown(() => client.close());

    test('last sheet with 1 thumbnail still reports the full sheet grid', () {
      // 17 thumbs, 4×4 sheet ⇒ sheet 0 full (16), sheet 1 has 1 thumb only.
      final svc = JellyfinTrickplayService.create(
        client: client,
        itemId: 'item-1',
        mediaSourceId: null,
        manifest: {
          320: _info(width: 320, height: 180, tileWidth: 4, tileHeight: 4, thumbnailCount: 17, interval: 1000),
        },
        fetchSheet: _fakeSheet,
      )!;
      final loc = svc.tileLocationFor(const Duration(seconds: 16))!;
      expect(loc.sheetIndex, 1);
      expect(loc.tileColumn, 0);
      expect(loc.tileRow, 0);
      expect(loc.sheetColumns, 4);
      expect(loc.sheetRows, 4);
    });
  });

  group('JellyfinTrickplayService — sheet URL forwarding', () {
    test('sheet URL includes selected width, sheet index, and MediaSourceId', () async {
      final client = await JellyfinClient.create(_conn());
      addTearDown(client.close);
      final svc = JellyfinTrickplayService.create(
        client: client,
        itemId: 'item-99',
        mediaSourceId: 'src-2',
        manifest: {320: _info(width: 320)},
        fetchSheet: _fakeSheet,
      )!;
      final url = svc.sheetUrlFor(1);
      final uri = Uri.parse(url);
      expect(uri.path, '/Videos/item-99/Trickplay/320/1.jpg');
      expect(uri.queryParameters['MediaSourceId'], 'src-2');
      expect(uri.queryParameters['ApiKey'], 'tok-abc');
    });

    test('sheet URL omits MediaSourceId when null', () async {
      final client = await JellyfinClient.create(_conn());
      addTearDown(client.close);
      final svc = JellyfinTrickplayService.create(
        client: client,
        itemId: 'item-99',
        mediaSourceId: null,
        manifest: {320: _info(width: 320)},
        fetchSheet: _fakeSheet,
      )!;
      final uri = Uri.parse(svc.sheetUrlFor(0));
      expect(uri.queryParameters.containsKey('MediaSourceId'), isFalse);
    });
  });

  group('JellyfinTrickplayService.getFrame — SheetScrubFrame integration', () {
    test('points at its tile on the sheet', () async {
      final client = await JellyfinClient.create(_conn());
      addTearDown(client.close);
      final svc = JellyfinTrickplayService.create(
        client: client,
        itemId: 'item-1',
        mediaSourceId: null,
        manifest: {320: _info(width: 320, tileWidth: 10, tileHeight: 5)},
        fetchSheet: _fakeSheet,
      )!;
      addTearDown(svc.dispose);
      final first = svc.getFrame(Duration.zero)! as SheetScrubFrame;
      expect(first.part, const Rect.fromLTWH(0, 0, 0.1, 0.2));
      expect(first.sourceTileSize, equals(const Size(320, 180)));
      final later = svc.getFrame(const Duration(seconds: 23))! as SheetScrubFrame;
      expect(later.image, first.image, reason: 'the same sheet');
      expect((later.tileColumn, later.tileRow), (3, 2));
      expect(later.part.left, closeTo(0.3, 1e-9));
      expect(later.part.top, closeTo(0.4, 1e-9));
      expect(svc.getFrame(const Duration(seconds: 50))!.image, isNot(first.image));
    });

    test('uses manifest thumbnail dimensions for non-16:9 previews', () async {
      final client = await JellyfinClient.create(_conn());
      addTearDown(client.close);
      final svc = JellyfinTrickplayService.create(
        client: client,
        itemId: 'item-1',
        mediaSourceId: null,
        manifest: {320: _info(width: 320, height: 240)},
        fetchSheet: _fakeSheet,
      )!;

      final frame = svc.getFrame(Duration.zero);

      expect(frame, isA<SheetScrubFrame>());
      expect(frame!.aspectRatio, closeTo(4 / 3, 0.0001));
      expect((frame as SheetScrubFrame).sourceTileSize, equals(const Size(320, 240)));
    });
  });

  testWidgets('hands out many pictures at once, and brings only the sheets it is told to', (tester) async {
    final client = (await tester.runAsync(() => JellyfinClient.create(_conn())))!;
    addTearDown(client.close);
    final fetched = <String>[];
    final svc = JellyfinTrickplayService.create(
      client: client,
      itemId: 'item-1',
      mediaSourceId: null,
      // 2x2 tiles per sheet, 9 thumbnails => sheets 0..2.
      manifest: {320: _info(interval: 10000, tileWidth: 2, tileHeight: 2, thumbnailCount: 9)},
      fetchSheet: (url, _) async {
        fetched.add(url);
        return Uint8List(1);
      },
    )!;
    expect(svc.step, const Duration(seconds: 10));
    final frames = [for (var scene = 0; scene < 9; scene++) svc.frameAt(svc.step! * scene)! as SheetScrubFrame];
    expect([for (final frame in frames) (frame.tileColumn, frame.tileRow)].take(5), [
      (0, 0),
      (1, 0),
      (0, 1),
      (1, 1),
      (0, 0),
    ]);
    expect(frames[3].image, frames[0].image);
    expect(frames[4].image, isNot(frames[0].image));
    await tester.pump(const Duration(seconds: 1));
    expect(fetched, isEmpty);

    svc.bring([svc.step! * 8, svc.step! * 7, svc.step! * 6]);
    await tester.pump(const Duration(seconds: 1));
    expect(fetched, [svc.sheetUrlFor(2), svc.sheetUrlFor(1)]);
    svc.dispose();
    expect(svc.step, isNull);
  });

  testWidgets('only small sheets come while the film needs the line', (tester) async {
    Future<List<String>> look({required int bandwidth}) async {
      final client = (await tester.runAsync(() => JellyfinClient.create(_conn())))!;
      addTearDown(client.close);
      final fetched = <String>[];
      final svc = JellyfinTrickplayService.create(
        client: client,
        itemId: 'item-1',
        mediaSourceId: null,
        manifest: {320: _info(interval: 10000, bandwidth: bandwidth)},
        fetchSheet: (url, _) async {
          fetched.add(url);
          return Uint8List(1);
        },
      )!;
      svc.getFrame(Duration.zero, lineIsFree: false);
      await tester.pump(const Duration(seconds: 1));
      expect(await svc.loadAhead(Duration.zero, lineIsFree: false), isTrue, reason: 'there is more to come');
      svc.dispose();
      return fetched;
    }

    // What Jellyfin tells about sheets of 1.2 MB and of 250 KB.
    expect(await look(bandwidth: 10054), isEmpty);
    expect(await look(bandwidth: 2000), hasLength(2));
  });

  test('brings the sheets around the place that plays, and then no more', () async {
    final client = await JellyfinClient.create(_conn());
    addTearDown(client.close);
    final fetched = <String>[];
    final svc = JellyfinTrickplayService.create(
      client: client,
      itemId: 'item-1',
      mediaSourceId: null,
      // 2x2 tiles per sheet, 9 thumbnails => sheets 0..2.
      manifest: {320: _info(tileWidth: 2, tileHeight: 2, thumbnailCount: 9)},
      fetchSheet: (url, _) async {
        fetched.add(url);
        return Uint8List(1);
      },
    )!;
    while (await svc.loadAhead(const Duration(seconds: 5))) {}
    expect(fetched, [svc.sheetUrlFor(1), svc.sheetUrlFor(2), svc.sheetUrlFor(0)]);
    svc.dispose();
    expect(await svc.loadAhead(Duration.zero), isFalse);
  });

  test('sheets made anew are not taken for the old ones', () async {
    final client = await JellyfinClient.create(_conn());
    addTearDown(client.close);
    Future<(String, String)> first(TrickplayInfo info) async {
      late (String, String) fetched;
      final svc = JellyfinTrickplayService.create(
        client: client,
        itemId: 'item-1',
        mediaSourceId: 'src-1',
        manifest: {320: info},
        fetchSheet: (url, name) async {
          fetched = (url, name);
          return Uint8List(1);
        },
      )!;
      await svc.loadAhead(Duration.zero);
      svc.dispose();
      return fetched;
    }

    final (url, name) = await first(_info(bandwidth: 10054));
    expect(name, isNot(contains('tok-abc')), reason: 'names are written to disk');
    expect(await first(_info(bandwidth: 10054)), (url, name));
    for (final (what, info) in [
      ('fewer on a sheet', _info(bandwidth: 10054, tileWidth: 5, tileHeight: 5)),
      ('another quality', _info(bandwidth: 5200)),
      ('further apart', _info(bandwidth: 10054, interval: 5000)),
    ]) {
      final (sameUrl, otherName) = await first(info);
      expect(sameUrl, url, reason: what);
      expect(otherName, isNot(name), reason: what);
    }
  });
}
