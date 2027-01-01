import 'dart:async';

import '../mpv/font_loader.dart';
import '../mpv/mpv.dart';
import '../models/subtitle_style.dart';
import '../utils/app_logger.dart';
import '../utils/codec_utils.dart';
import 'settings_service.dart';
import 'subtitle_look.dart';

/// How large subtitles are shown, in percent of the size the film or the
/// viewer's font size gives them. Set while a film plays, and kept.
abstract final class SubtitleScale {
  static const int usual = 100;
  static const int step = 10;
  static const int smallest = 50;
  static const int largest = 200;

  /// The properties a new player needs for the stored size: mpv starts at the
  /// usual one by itself.
  static List<(String, String)> startPropertiesOf(SettingsService settings) => [
    for (final property in propertiesOf(settings))
      if (property.$1 != 'sub-scale' || settings.read(SettingsService.subtitleScale) != usual) property,
  ];

  /// The properties mpv needs for the stored size.
  ///
  /// Subtitles that bring their own look (ASS) only follow a size once the
  /// viewer's look may touch them, so the policy for those goes along with it.
  /// It is the one for [look] instead of the stored look while that is tried.
  static List<(String, String)> propertiesOf(SettingsService settings, {SubtitleLook? look}) {
    final percent = settings.read(SettingsService.subtitleScale);
    final policy = (look ?? SubtitleLook.read(settings)).policyIn(settings);
    final follows = percent != usual && (policy == SubAssOverride.no || policy == SubAssOverride.yes);
    return [
      ('sub-ass-override', follows ? SubAssOverride.scale.name : policy.name),
      ('sub-scale', (percent / 100).toString()),
    ];
  }

  /// Keeps [percent] and shows it at once.
  static Future<void> change(Player player, SettingsService settings, int percent) async {
    await settings.write(SettingsService.subtitleScale, percent);
    if (player.playerType == 'exoplayer') return applyNativeSubtitleStyle(player, settings);
    for (final (name, value) in propertiesOf(settings)) {
      await player.setProperty(name, value);
    }
  }
}

/// Shows [look] on [player] without keeping it, or the stored one.
Future<void> showSubtitleLook(Player player, SettingsService settings, [SubtitleLook? look]) async {
  final shown = look ?? SubtitleLook.read(settings);
  final typeface = shown.typefaceIn(settings, styled: _showsStyledSubtitles(player.state.track));
  await writeSubtitleLook(player, [
    for (final (name, value) in shown.properties) (name, name == 'sub-font' ? typeface : value),
    ...SubtitleScale.propertiesOf(settings, look: shown),
  ]);
  if (player.playerType == 'exoplayer') await applyNativeSubtitleStyle(player, settings, look: shown);
}

bool _showsStyledSubtitles(TrackSelection tracks) => CodecUtils.isStyledSubtitleCodec(tracks.subtitle?.codec);

/// Keeps the typeface of the chosen style away from subtitles that bring a look
/// of their own and keep it, whenever [player] changes to those and back.
StreamSubscription<bool> fitSubtitleTypeface(Player player, SettingsService settings) {
  var styled = false;
  return player.streams.track.map(_showsStyledSubtitles).listen((now) {
    if (now == styled) return;
    styled = now;
    final look = SubtitleLook.read(settings);
    if (look.style == SubtitleStyle.classic) return;
    unawaited(writeSubtitleLook(player, [('sub-font', look.typefaceIn(settings, styled: now))]));
  });
}

/// Writes [properties] one by one: a look is never a reason to fail playback,
/// and an mpv that does not know one of them still takes the others.
Future<void> writeSubtitleLook(Player player, List<(String, String)> properties) async {
  for (final (name, value) in properties) {
    try {
      await player.setProperty(name, value);
    } catch (error) {
      appLogger.w('Subtitle look: $name not applied', error: error);
    }
  }
}

/// Hands the viewer's subtitle look to ExoPlayer, which draws subtitles
/// itself; mpv is styled by its `sub-*` properties.
Future<void> applyNativeSubtitleStyle(Player player, SettingsService settings, {SubtitleLook? look}) async {
  final shown = look ?? SubtitleLook.read(settings);
  final style = shown.style;
  return player.setSubtitleStyle(
    fontSize: settings.read(SettingsService.subtitleFontSize) * settings.read(SettingsService.subtitleScale) / 100,
    textColor: shown.textColor,
    borderSize: shown.outline.toDouble(),
    borderColor: shown.outlineColor,
    bgColor: shown.boxColor,
    bgOpacity: shown.boxOpacity,
    subtitlePosition: settings.read(SettingsService.subtitlePosition),
    bold: shown.bold,
    italic: shown.italic,
    anchorToScreen: settings.read(SettingsService.subtitleAnchorToScreen),
    fontPath: style == SubtitleStyle.classic ? null : await SubtitleFontLoader.pathOf(style.name),
    blur: style.blur,
    shadow: shown.hasBox ? 0 : style.shadow,
  );
}
