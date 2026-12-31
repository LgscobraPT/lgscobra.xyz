import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plezy/mpv/player/player.dart';
import 'package:plezy/mpv/player/player_state.dart';
import 'package:plezy/services/ambient_lighting_service.dart';

import '../test_helpers/io_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late PathProviderPlatform originalPathProvider;
  late Directory temporaryRoot;

  setUp(() {
    originalPathProvider = PathProviderPlatform.instance;
    temporaryRoot = Directory.systemTemp.createTempSync('plezy_ambient_test_');
    PathProviderPlatform.instance = FakePathProvider(temporaryRoot);
  });

  tearDown(() {
    PathProviderPlatform.instance = originalPathProvider;
    temporaryRoot.deleteSync(recursive: true);
  });

  test('enable hands mpv the picture aspect for subtitle placement before stretching the frame', () async {
    final player = _AmbientPlayer();
    final service = AmbientLightingService(player);

    await service.enable(16 / 9);

    final subRect = player.propertyWrites.indexWhere((write) => write.$1 == 'sub-video-rect-aspect');
    final fill = player.propertyWrites.indexOf(('keepaspect', 'no'));
    expect(subRect, isNot(-1));
    expect(fill, isNot(-1));
    expect(subRect, lessThan(fill));
    expect(double.parse(player.propertyWrites[subRect].$2), closeTo(16 / 9, 0.0001));
  });

  test('disable restores the letterbox and subtitle placement to the displayed video rect', () async {
    final player = _AmbientPlayer();
    final service = AmbientLightingService(player);

    await service.enable(16 / 9);
    player.propertyWrites.clear();
    await service.disable();

    expect(service.isEnabled, isFalse);
    expect(player.propertyWrites, containsAll([('keepaspect', 'yes'), ('sub-video-rect-aspect', 'no')]));
  });

  test('a rejected subtitle rect write leaves the frame untouched', () async {
    final player = _AmbientPlayer()..setPropertyError = StateError('unknown property');
    final service = AmbientLightingService(player);

    await service.enable(16 / 9);

    expect(service.isEnabled, isFalse);
    expect(player.propertyWrites.map((write) => write.$1), isNot(contains('keepaspect')));
    expect(player.commands, isEmpty);
  });

  test('a picture of another shape gets its own light, over a plain letterbox in between', () async {
    final player = _AmbientPlayer();
    final service = AmbientLightingService(player);

    await service.enable(16 / 9);
    player.propertyWrites.clear();
    await service.enable(2.39);

    expect(player.propertyWrites, [
      ('keepaspect', 'yes'),
      ('sub-video-rect-aspect', 'no'),
      ('sub-video-rect-aspect', '2.39'),
      ('keepaspect', 'no'),
    ]);
    final [first, removed, second] = player.commands;
    expect(removed, ['change-list', 'glsl-shaders', 'remove', first.last]);
    expect(File(second.last).readAsStringSync(), contains('#define ASPECT 2.39000000\n'));
    expect(File(second.last).readAsStringSync(), isNot(contains('#define ASPECT @')));
  });

  test('the same picture again changes nothing', () async {
    final player = _AmbientPlayer();
    final service = AmbientLightingService(player);

    await service.enable(2.39);
    player.propertyWrites.clear();
    player.commands.clear();
    await service.enable(2.39);

    expect(player.propertyWrites, isEmpty);
    expect(player.commands, isEmpty);
  });

  test('off and on again right away ends up on', () async {
    final player = _AmbientPlayer();
    final service = AmbientLightingService(player);

    await service.enable(2.39);
    await Future.wait([service.disable(), service.enable(2.39)]);

    expect(service.isEnabled, isTrue);
    expect(player.propertyWrites.last, ('keepaspect', 'no'));
  });

  test('a driver that cannot run the light gets black bars for good', () async {
    final player = _AmbientPlayer();
    final service = AmbientLightingService(player);

    await service.enable(2.39);
    await service.giveUp();

    expect(service.isEnabled, isFalse);
    expect(service.isSupported, isFalse);
    expect(player.propertyWrites, contains(('keepaspect', 'yes')));

    player.propertyWrites.clear();
    await service.enable(2.39);
    expect(player.propertyWrites, isEmpty);
  });

  test('no light, and no stretched film, where mpv is told to leave shaders out', () async {
    final player = _AmbientPlayer()..properties['gpu-dumb-mode'] = 'yes';
    final service = AmbientLightingService(player);

    await service.enable(2.39);

    expect(service.isEnabled, isFalse);
    expect(service.isSupported, isFalse);
    expect(player.propertyWrites, isEmpty);
    expect(player.commands, isEmpty);
  });

  test('knows a graphics card without shaders from what the player says about other things', () {
    const none = AmbientLightingService.tellsOfNoShaders;
    expect(none('libmpv_render', 'High bit depth FBOs unsupported. Enabling dumb mode.'), isTrue);
    expect(none('vo/gpu', 'High bit depth FBOs unsupported. Enabling dumb mode.'), isTrue);

    // It says this when there is nothing to do that needs one.
    expect(none('libmpv_render', 'No advanced processing required. Enabling dumb mode.'), isFalse);
    expect(none('ffmpeg', 'FBOs unsupported'), isFalse);
  });

  test('knows a broken shader from what the player says about other things', () {
    const broken = AmbientLightingService.tellsOfBrokenShader;
    // As mpv 0.41 says it with each of its two renderers.
    expect(broken('vo/gpu-next/libplacebo', 'shader compile log (status=0):'), isTrue);
    expect(broken('vo/gpu-next/libplacebo', 'Failed creating render pass for dispatch'), isTrue);
    expect(broken('libmpv_render', 'fragment shader compile log (status=0):'), isTrue);

    expect(broken('libmpv_render', 'fragment shader compile log (status=1):'), isFalse);
    expect(broken('ffmpeg/video', 'h264: failed creating pass'), isFalse);
    expect(broken('vo/gpu-next', 'Failed presenting frame'), isFalse);
  });

  test('where the film has a surface of its own the app paints, and the player is left alone', () async {
    final player = _AmbientPlayer();
    final service = AmbientLightingService(player, paints: true);

    expect(service.isSupported, isTrue);
    await service.enable(2.39);
    expect(service.isEnabled, isTrue);
    expect(service.paintedAspect.value, 2.39);

    // That is about mpv's shaders.
    await service.giveUp();
    expect(service.paintedAspect.value, 2.39);

    await service.disable();
    expect(service.paintedAspect.value, isNull);
    expect(player.propertyWrites, isEmpty);
    expect(player.commands, isEmpty);
  });
}

class _AmbientPlayer implements Player {
  final List<(String, String)> propertyWrites = [];
  final List<List<String>> commands = [];
  final Map<String, String> properties = {};
  Object? setPropertyError;

  @override
  Future<String?> getProperty(String name) async => properties[name];

  @override
  PlayerState get state => const PlayerState();

  @override
  String get playerType => 'mpv';

  @override
  Future<void> command(List<String> command) async => commands.add(command);

  @override
  Future<void> setProperty(String name, String value) {
    propertyWrites.add((name, value));
    final error = setPropertyError;
    if (error != null) return Future<void>.error(error);
    return Future<void>.value();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
