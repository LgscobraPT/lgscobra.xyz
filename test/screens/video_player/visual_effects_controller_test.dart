import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plezy/mpv/player/player.dart';
import 'package:plezy/mpv/player/player_state.dart';
import 'package:plezy/providers/shader_provider.dart';
import 'package:plezy/screens/video_player/visual_effects_controller.dart';
import 'package:plezy/services/ambient_lighting_service.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/video_filter_manager.dart';
import 'package:plezy/widgets/video_controls/widgets/player_toast_indicator.dart';

import '../../test_helpers/io_fakes.dart';
import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late PathProviderPlatform previousPathProvider;
  late Directory tmpRoot;

  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    final settings = await SettingsService.getInstance();
    await settings.write(SettingsService.ambientLighting, true);
    previousPathProvider = PathProviderPlatform.instance;
    tmpRoot = Directory.systemTemp.createTempSync('plezy_visual_effects_test_');
    PathProviderPlatform.instance = FakePathProvider(tmpRoot);
  });

  tearDown(() {
    SettingsService.resetForTesting();
    PathProviderPlatform.instance = previousPathProvider;
    tmpRoot.deleteSync(recursive: true);
  });

  ({VisualEffectsController controller, AmbientLightingService light, VideoFilterManager filters}) harness(
    Player player, {
    // A 20:9 phone in landscape, so the window aspect differs from the films'.
    Size window = const Size(2400, 1080),
  }) {
    final light = AmbientLightingService(player);
    final filters = VideoFilterManager(player: player, initialPlayerSize: window);
    final shaderProvider = ShaderProvider();
    final toast = PlayerToastController();
    addTearDown(filters.dispose);
    addTearDown(shaderProvider.dispose);
    addTearDown(toast.dispose);
    return (
      light: light,
      filters: filters,
      controller: VisualEffectsController(
        player: () => player,
        shaderService: () => null,
        ambientLighting: () => light,
        filterManager: () => filters,
        metadata: () => testMediaItem(),
        shaderProvider: () => shaderProvider,
        isMounted: () => true,
        requestRebuild: () {},
        toast: toast,
      ),
    );
  }

  // #2447: the next episode played in place with ambient lighting on placed
  // its subtitles against the whole window. The first-frame pass re-reads the
  // picture aspect from dwidth/dheight, and the fill used to come from
  // video-aspect-override, which mpv folds into exactly those properties.
  test('an in-place swap places subtitles against the new picture, not the window', () async {
    final player = _MpvGeometryPlayer(width: 1920, height: 1080);
    final (:controller, :light, filters: _) = harness(player);

    await controller.onFirstFrame();
    expect(light.isEnabled, isTrue);
    expect(player.subtitleRectAspect, closeTo(16 / 9, 0.0001));

    // The next item loads into the same player with the effect still on.
    player.loadPicture(width: 1920, height: 800);
    await controller.onFirstFrame();

    expect(light.isEnabled, isTrue);
    expect(player.subtitleRectAspect, closeTo(2.4, 0.0001));
  });

  test('a picture that fills the window has no bars to light, until the window changes', () async {
    final player = _MpvGeometryPlayer(width: 1920, height: 1080);
    final (:controller, :light, :filters) = harness(player, window: const Size(1600, 900));

    await controller.onFirstFrame();
    expect(light.isEnabled, isFalse);

    filters.updatePlayerSize(const Size(900, 1600));
    await controller.syncAmbientLighting();
    expect(light.isEnabled, isTrue);
  });

  test('zooming and stretching put the light out, going back brings it on again', () async {
    final player = _MpvGeometryPlayer(width: 1920, height: 800);
    final (:controller, :light, filters: _) = harness(player);
    await controller.onFirstFrame();
    expect(light.isEnabled, isTrue);

    controller.setZoom(1.5);
    await controller.syncAmbientLighting();
    expect(light.isEnabled, isFalse);
    controller.resetZoom();
    await controller.syncAmbientLighting();
    expect(light.isEnabled, isTrue);

    // Stretched over the window: mpv reports the window's shape meanwhile.
    controller.chooseBoxFitMode(2);
    await controller.syncAmbientLighting();
    expect(light.isEnabled, isFalse);
    controller.chooseBoxFitMode(0);
    await controller.syncAmbientLighting();
    expect(light.isEnabled, isTrue);
    expect(player.subtitleRectAspect, closeTo(2.4, 0.0001));
  });

  test('the small window shows the picture alone', () async {
    final player = _MpvGeometryPlayer(width: 1920, height: 800);
    final (:controller, :light, :filters) = harness(player);
    await controller.onFirstFrame();

    filters.enterPipMode();
    await controller.syncAmbientLighting();
    expect(light.isEnabled, isFalse);

    filters.exitPipMode();
    await controller.syncAmbientLighting();
    expect(light.isEnabled, isTrue);
  });

  test('the switch is remembered, and turning it on goes back to the whole picture', () async {
    final player = _MpvGeometryPlayer(width: 1920, height: 800);
    final (:controller, :light, :filters) = harness(player);
    await controller.onFirstFrame();

    await controller.toggleAmbientLighting();
    expect(light.isEnabled, isFalse);
    expect(SettingsService.instance.read(SettingsService.ambientLighting), isFalse);

    controller.setZoom(1.5);
    await controller.toggleAmbientLighting();
    expect(filters.zoomScale, 1.0);
    expect(light.isEnabled, isTrue);
    expect(SettingsService.instance.read(SettingsService.ambientLighting), isTrue);
  });

  test('a shader the driver refuses is taken off, so the film is not left stretched', () async {
    final player = _MpvGeometryPlayer(width: 1920, height: 800);
    final (:controller, :light, filters: _) = harness(player);
    await controller.onFirstFrame();
    expect(player.keepsAspect, isFalse);

    controller.onPlayerLog('vo/gpu-next/libplacebo', 'Failed creating render pass for dispatch');
    await light.disable();

    expect(player.keepsAspect, isTrue);
    await controller.syncAmbientLighting();
    expect(light.isEnabled, isFalse);
  });

  test('a graphics card without shaders is known before the film shows, and it keeps its shape', () async {
    final player = _MpvGeometryPlayer(width: 1920, height: 800);
    final (:controller, :light, filters: _) = harness(player);
    controller.onPlayerLog('libmpv_render', 'High bit depth FBOs unsupported. Enabling dumb mode.');

    await controller.onFirstFrame();

    expect(light.isEnabled, isFalse);
    expect(light.isSupported, isFalse);
    expect(player.keepsAspect, isTrue);
  });
}

/// Answers picture geometry the way mpv does: `video-aspect-override` rewrites
/// the display size `dwidth`/`dheight` report, `keepaspect` only changes how
/// the VO scales the frame and leaves them alone.
class _MpvGeometryPlayer implements Player {
  _MpvGeometryPlayer({required this._width, required this._height});

  int _width;
  int _height;
  double? _aspectOverride;
  double? subtitleRectAspect;
  bool keepsAspect = true;

  void loadPicture({required int width, required int height}) {
    _width = width;
    _height = height;
  }

  @override
  PlayerState get state => const PlayerState();

  @override
  String get playerType => 'mpv';

  @override
  Future<String?> getProperty(String name) async {
    final override = _aspectOverride;
    return switch (name) {
      'dwidth' => '$_width',
      'dheight' => override == null ? '$_height' : '${(_width / override).round()}',
      _ => null,
    };
  }

  @override
  Future<void> setProperty(String name, String value) async {
    switch (name) {
      case 'video-aspect-override':
        _aspectOverride = value == 'no' ? null : double.parse(value);
      case 'sub-video-rect-aspect':
        subtitleRectAspect = value == 'no' ? null : double.parse(value);
      case 'keepaspect':
        keepsAspect = value == 'yes';
    }
  }

  @override
  Future<void> command(List<String> args) async {}

  @override
  Future<void> setBoxFitMode(int mode) async {}

  @override
  Future<void> setVideoZoom(double scale) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
