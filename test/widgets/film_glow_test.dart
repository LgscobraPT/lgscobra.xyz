import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/mpv/player/picture_reading.dart';
import 'package:plezy/swipe/film_light.dart';
import 'package:plezy/widgets/film_glow.dart';

void main() {
  const columns = 16;
  const rows = 9;

  Uint8List fields((int, int, int) Function(int column, int row) color) {
    final rgb = Uint8List(columns * rows * 3);
    for (var row = 0; row < rows; row++) {
      for (var column = 0; column < columns; column++) {
        final (red, green, blue) = color(column, row);
        rgb.setAll((row * columns + column) * 3, [red, green, blue]);
      }
    }
    return rgb;
  }

  Future<List<int> Function(int x, int y)> painted(
    LightField field, {
    required double aspect,
    required int width,
    required int height,
  }) async {
    final light = ValueNotifier(field);
    addTearDown(light.dispose);
    final recorder = ui.PictureRecorder();
    FilmGlowPainter(light, aspect: aspect, pixel: 1).paint(Canvas(recorder), Size(width.toDouble(), height.toDouble()));
    final image = await recorder.endRecording().toImage(width, height);
    final bytes = (await image.toByteData())!;
    image.dispose();
    return (x, y) => [for (var part = 0; part < 4; part++) bytes.getUint8((y * width + x) * 4 + part)];
  }

  group('the light', () {
    test('takes the colours at the edge of the picture and leaves the picture alone', () async {
      // A red sky over a blue sea, in cinema format on a 16:9 screen.
      final field = LightField.fromBytes(
        fields((_, row) => row < 5 ? (220, 30, 20) : (20, 40, 220)),
        columns: columns,
        rows: rows,
      );
      final at = await painted(field, aspect: 2.4, width: 480, height: 270);

      // Bars of 35 above and below the picture.
      final [skyRed, _, skyBlue, _] = at(240, 30);
      expect(skyRed, greaterThan(100));
      expect(skyBlue, lessThan(30));
      final [seaRed, _, seaBlue, _] = at(240, 239);
      expect(seaBlue, greaterThan(100));
      expect(seaRed, lessThan(30));

      // To the pixel: the picture stands from 35 to 234.
      expect(at(240, 34).last, greaterThan(100));
      expect(at(240, 35), [0, 0, 0, 0]);
      expect(at(240, 135), [0, 0, 0, 0]);
      expect(at(240, 234), [0, 0, 0, 0]);
      expect(at(240, 235).last, greaterThan(100));
    });

    test('fades out towards the end of the screen', () async {
      final field = LightField.fromBytes(fields((_, _) => (200, 160, 90)), columns: columns, rows: rows);
      final at = await painted(field, aspect: 2.4, width: 480, height: 270);
      final downwards = [
        for (final y in [1, 9, 17, 25, 33]) at(240, y).first,
      ];
      expect(downwards, [...downwards]..sort());
      expect(downwards.first, lessThan(20));
      expect(downwards.last, greaterThan(90));
    });

    test('stands at the sides of an old film', () async {
      final field = LightField.fromBytes(
        fields((column, _) => column < 8 ? (30, 200, 40) : (200, 40, 160)),
        columns: columns,
        rows: rows,
      );
      final at = await painted(field, aspect: 4 / 3, width: 480, height: 270);
      // Bars of 60 left and right.
      expect(at(55, 135)[1], greaterThan(at(55, 135)[0] + 40));
      expect(at(424, 135)[0], greaterThan(at(424, 135)[1] + 40));
      expect(at(240, 135), [0, 0, 0, 0]);
    });

    test('of a black picture is nothing at all', () async {
      final at = await painted(LightField.dark(columns: columns, rows: rows), aspect: 2.4, width: 480, height: 270);
      expect(at(240, 34), [0, 0, 0, 0]);
    });
  });

  group('looking at the film', () {
    Future<void> show(WidgetTester tester, _EyedPlayer player, ValueNotifier<double?> aspect) => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: FilmGlow(player: player, aspect: aspect),
      ),
    );

    LightField? shown(WidgetTester tester) {
      final paints = tester
          .widgetList<CustomPaint>(find.descendant(of: find.byType(FilmGlow), matching: find.byType(CustomPaint)))
          .map((paint) => paint.painter)
          .whereType<FilmGlowPainter>();
      return paints.isEmpty ? null : paints.single.light.value;
    }

    testWidgets('goes on while it plays and follows it softly', (tester) async {
      final player = _EyedPlayer(fields((_, _) => (255, 0, 0)));
      addTearDown(player.dispose);
      final aspect = ValueNotifier<double?>(2.4);
      addTearDown(aspect.dispose);
      await show(tester, player, aspect);
      expect(player.looks, 0);

      await tester.pump(const Duration(milliseconds: 40));
      await tester.pump(const Duration(milliseconds: 40));
      final (early, _, _) = shown(tester)!.at(0.5, 0.5);
      expect(early, inExclusiveRange(0, 0.5));

      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
      final (late, _, _) = shown(tester)!.at(0.5, 0.5);
      expect(late, greaterThan(0.95));
      // Six times a second or so, not with every step.
      expect(player.looks, inInclusiveRange(8, 13));

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('stops on a still picture and starts again after a jump', (tester) async {
      final player = _EyedPlayer(fields((_, _) => (0, 200, 0)))..playing = false;
      addTearDown(player.dispose);
      final aspect = ValueNotifier<double?>(2.4);
      addTearDown(aspect.dispose);
      await show(tester, player, aspect);
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
      final looks = player.looks;
      expect(looks, greaterThan(0));
      expect(tester.binding.transientCallbackCount, 0);
      await tester.pump(const Duration(seconds: 2));
      expect(player.looks, looks);

      player.rgb = fields((_, _) => (0, 0, 200));
      player.restarts.add(null);
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(player.looks, greaterThan(looks));
      final (_, green, blue) = shown(tester)!.at(0.5, 0.5);
      expect(blue, greaterThan(0.7));
      expect(green, lessThan(0.05));
    });

    testWidgets('gives up where the film cannot be read', (tester) async {
      final player = _EyedPlayer(null);
      addTearDown(player.dispose);
      final aspect = ValueNotifier<double?>(2.4);
      addTearDown(aspect.dispose);
      await show(tester, player, aspect);
      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(player.looks, 12);
    });

    testWidgets('is not there while the light is off', (tester) async {
      final player = _EyedPlayer(fields((_, _) => (0, 200, 0)));
      addTearDown(player.dispose);
      final aspect = ValueNotifier<double?>(null);
      addTearDown(aspect.dispose);
      await show(tester, player, aspect);
      await tester.pump(const Duration(seconds: 1));
      expect(shown(tester), isNull);
      expect(player.looks, 0);
    });
  });
}

class _EyedPlayer implements PictureReading {
  _EyedPlayer(this.rgb);

  Uint8List? rgb;
  bool playing = true;
  int looks = 0;
  final restarts = StreamController<void>.broadcast(sync: true);

  @override
  Future<void> dispose({bool preserveDisplayMode = false}) => restarts.close();

  @override
  PlayerState get state => PlayerState(playing: playing);

  @override
  late final PlayerStreams streams = _Streams(restarts.stream);

  @override
  Future<PictureColors?> readPicture({required double aspect, required int columns, required int rows}) async {
    looks++;
    return switch (rgb) {
      final rgb? => (rgb: rgb, aspect: aspect),
      null => null,
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Streams implements PlayerStreams {
  _Streams(this.playbackRestart);

  @override
  final Stream<void> playbackRestart;

  @override
  Stream<bool> get playing => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
