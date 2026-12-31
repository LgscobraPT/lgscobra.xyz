import 'dart:async';

import 'package:material_symbols_icons/symbols.dart';

import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../models/shader_preset.dart';
import '../../mpv/mpv.dart';
import '../../providers/shader_provider.dart';
import '../../services/ambient_lighting_service.dart';
import '../../services/scoped_player_prefs.dart';
import '../../services/settings_service.dart';
import '../../services/shader_service.dart';
import '../../services/video_filter_manager.dart';
import '../../utils/app_logger.dart';
import '../../widgets/video_controls/widgets/player_toast_indicator.dart';

/// Shader presets, the light around the film, and video zoom/boxfit for the player
/// screen.
///
/// Plain State-owned helper. The shader, ambient-lighting, and video-filter
/// services are injected as late-bound getters — all three are created per
/// playback attempt and nulled during teardown, so caching them here would
/// touch freed services after an in-place reload. Owns no resources; rebuilds
/// go through the single [_requestRebuild] callback (never a ChangeNotifier:
/// each call is already a full-screen setState).
class VisualEffectsController {
  VisualEffectsController({
    required this._player,
    required this._shaderService,
    required this._ambientLighting,
    required this._filterManager,
    required this._metadata,
    required this._shaderProvider,
    required this._isMounted,
    required this._requestRebuild,
    required this._toast,
  });

  final Player? Function() _player;
  final ShaderService? Function() _shaderService;
  final AmbientLightingService? Function() _ambientLighting;
  final VideoFilterManager? Function() _filterManager;
  final MediaItem Function() _metadata;
  final ShaderProvider Function() _shaderProvider;
  final bool Function() _isMounted;
  final void Function() _requestRebuild;
  final PlayerToastController _toast;

  /// Apply the scope-resolved shader preset on playback start.
  /// Reads directly from SettingsService (synchronous SharedPreferences) to
  /// avoid a race with ShaderProvider's async initialization.
  Future<void> applySavedPreset() async {
    final shaderService = _shaderService();
    if (shaderService == null || !shaderService.isSupported) return;

    try {
      final shaderProvider = _shaderProvider();
      await SettingsService.getInstance();
      final presetId = ScopedPlayerPrefs.resolve(ScopedPlayerPrefs.shaderPreset, _metadata());
      final preset =
          (shaderProvider.initialized ? shaderProvider.findPresetById(presetId) : ShaderPreset.fromId(presetId)) ??
          ShaderPreset.none;
      await shaderService.applyPreset(preset);
      if (!_isMounted()) return;
      shaderProvider.setCurrentPreset(preset);
    } catch (e) {
      appLogger.d('Could not apply shader preset', error: e);
    }
  }

  /// The picture's display aspect, or null before mpv has decoded a frame:
  /// `dwidth`/`dheight` are unavailable until then.
  Future<double?> _readVideoAspect() async {
    final dwidth = await _player()?.getProperty('dwidth');
    final dheight = await _player()?.getProperty('dheight');
    if (dwidth == null || dheight == null) return null;
    final w = double.tryParse(dwidth);
    final h = double.tryParse(dheight);
    if (w == null || h == null || h == 0) return null;
    return w / h;
  }

  /// Whether the viewer wants light around the film. It shows where there are
  /// black bars to light, see [syncAmbientLighting].
  bool get wantsAmbientLighting => SettingsService.instance.read(SettingsService.ambientLighting);

  /// The picture's own shape. Null until it is read, and again once it may be
  /// another one.
  double? _pictureAspect;

  /// Bars thinner than this share of the window are not worth a light.
  static const double _thinnestBars = 0.015;

  /// In-progress [syncAmbientLighting]; concurrent callers mark it dirty and
  /// share it.
  Future<void>? _ambientSync;
  bool _ambientDirty = false;

  /// Brings the light around the film in line with what is on screen: on while
  /// it is wanted and the picture leaves black bars, off when it is zoomed,
  /// cropped, stretched or in the small window. Call it after any of that
  /// changed.
  Future<void> syncAmbientLighting() {
    _ambientDirty = true;
    return _ambientSync ??= _runAmbientSync().whenComplete(() => _ambientSync = null);
  }

  Future<void> _runAmbientSync() async {
    while (_ambientDirty) {
      _ambientDirty = false;
      final service = _ambientLighting();
      if (service == null || !_isMounted()) return;
      if (_noShaders) await service.giveUp();
      final aspect = service.isSupported ? await _aspectToLight() : null;
      // Something changed while the player was asked.
      if (_ambientDirty) continue;
      aspect == null ? await service.disable() : await service.enable(aspect);
    }
  }

  /// The picture's shape, or null where there is nothing to light.
  Future<double?> _aspectToLight() async {
    if (!_hadFirstFrame || !wantsAmbientLighting) return null;
    final filters = _filterManager();
    if (filters == null || !filters.leavesBars) return null;
    if (_pictureAspect == null) {
      // Stretching rewrites the shape mpv reports; wait until that is undone.
      await filters.updateVideoFilter();
      _pictureAspect = await _readVideoAspect();
    }
    final aspect = _pictureAspect;
    final window = filters.playerSize;
    if (aspect == null || window == null || window.isEmpty) return null;
    final shape = aspect / (window.width / window.height);
    return 1 - (shape < 1 ? shape : 1 / shape) >= _thinnestBars ? aspect : null;
  }

  /// mpv said so, maybe before there was anything to light.
  bool _noShaders = false;

  /// The driver could not run what lights the bars.
  void onPlayerLog(String prefix, String text) {
    final service = _ambientLighting();
    if (AmbientLightingService.tellsOfNoShaders(prefix, text)) {
      _noShaders = true;
      unawaited(service?.giveUp());
    } else if (service != null && service.isEnabled && AmbientLightingService.tellsOfBrokenShader(prefix, text)) {
      unawaited(service.giveUp());
    }
  }

  bool _hadFirstFrame = false;

  /// The pass in flight for the current first frame; concurrent first-frame
  /// callers await the same one.
  Future<void>? _firstFramePass;

  /// Everything that needs the picture mpv presents, run at each item's first
  /// frame — the initial start and every in-place swap — and awaited by the
  /// first-frame latch before that frame is revealed:
  ///
  /// - the light around the film, whose shape a swapped item may have changed;
  /// - the NVScaler HDR skip, decided against this item's colour params
  ///   instead of the previous file's or none at all.
  ///
  /// Concurrent callers share one pass; a pass started after one completed
  /// re-reads the same properties and changes nothing.
  Future<void> onFirstFrame() {
    return _firstFramePass ??= _runFirstFramePass().whenComplete(() => _firstFramePass = null);
  }

  Future<void> _runFirstFramePass() async {
    try {
      _hadFirstFrame = true;
      _pictureAspect = null;
      await syncAmbientLighting();
      await _reapplyShaderForContent();
    } catch (e, st) {
      // Never hold the reveal over an effect.
      appLogger.w('Visual effects: first-frame pass failed', error: e, stackTrace: st);
    }
  }

  Future<void> _reapplyShaderForContent() async {
    final shaderService = _shaderService();
    if (shaderService == null || !shaderService.isSupported) return;
    if (await shaderService.reapplyForContent() && _isMounted()) _requestRebuild();
  }

  /// Applies the BoxFit mode the viewer picked: 0 contain, 1 cover, 2 fill.
  void chooseBoxFitMode(int mode) {
    // Off first: it would light a picture that has just taken another shape.
    if (mode != 0) unawaited(_ambientLighting()?.disable());
    _filterManager()?.chooseBoxFitMode(mode);
    unawaited(syncAmbientLighting());
    _requestRebuild();
  }

  void _showZoomToast(double zoomScale) {
    _toast.show(Symbols.zoom_in_rounded, t.videoControls.zoomPercent(percent: (zoomScale * 100).round()));
  }

  /// Reads the item at call time so a change after an in-place episode swap
  /// keys against the item actually on screen.
  void _persistZoom(double zoomScale) {
    unawaited(ScopedPlayerPrefs.write(ScopedPlayerPrefs.videoZoom, _metadata(), zoomScale));
  }

  double setZoom(double zoomScale, {bool showToast = true}) {
    final filterManager = _filterManager();
    if (filterManager == null) return 1.0;

    if (VideoFilterManager.normalizeZoomScale(zoomScale) != 1.0) unawaited(_ambientLighting()?.disable());
    final next = filterManager.setZoomScale(zoomScale);
    unawaited(syncAmbientLighting());
    _persistZoom(next);
    if (showToast) _showZoomToast(next);
    if (_isMounted()) _requestRebuild();
    return next;
  }

  /// End of a pinch. The gesture mutates the filter manager directly on
  /// every tick, so it toasts and persists once, here.
  void commitPinchZoom() {
    final zoomScale = _filterManager()?.zoomScale;
    if (zoomScale == null) return;
    unawaited(syncAmbientLighting());
    _showZoomToast(zoomScale);
    _persistZoom(zoomScale);
  }

  void zoomIn() {
    final current = _filterManager()?.zoomScale ?? 1.0;
    setZoom(current + VideoFilterManager.zoomStep);
  }

  void zoomOut() {
    final current = _filterManager()?.zoomScale ?? 1.0;
    setZoom(current - VideoFilterManager.zoomStep);
  }

  void resetZoom() {
    setZoom(1.0);
  }

  /// Turns the light around the film on or off, from now on.
  Future<void> toggleAmbientLighting() async {
    final wanted = !wantsAmbientLighting;
    final settings = await SettingsService.getInstance();
    await settings.write(SettingsService.ambientLighting, wanted);
    // Turning it on should show it.
    if (wanted) _filterManager()?.resetToContain();
    await syncAmbientLighting();
    if (_isMounted()) _requestRebuild();
  }
}
