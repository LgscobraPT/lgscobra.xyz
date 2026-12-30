import '../mpv/mpv.dart';
import 'settings_service.dart';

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
  static List<(String, String)> propertiesOf(SettingsService settings) {
    final percent = settings.read(SettingsService.subtitleScale);
    final policy = settings.read(SettingsService.subAssOverride);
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

/// Hands the viewer's subtitle look to ExoPlayer, which draws subtitles
/// itself; mpv is styled by its `sub-*` properties.
Future<void> applyNativeSubtitleStyle(Player player, SettingsService settings) => player.setSubtitleStyle(
  fontSize: settings.read(SettingsService.subtitleFontSize) * settings.read(SettingsService.subtitleScale) / 100,
  textColor: settings.read(SettingsService.subtitleTextColor),
  borderSize: settings.read(SettingsService.subtitleBorderSize).toDouble(),
  borderColor: settings.read(SettingsService.subtitleBorderColor),
  bgColor: settings.read(SettingsService.subtitleBackgroundColor),
  bgOpacity: settings.read(SettingsService.subtitleBackgroundOpacity),
  subtitlePosition: settings.read(SettingsService.subtitlePosition),
  bold: settings.read(SettingsService.subtitleBold),
  italic: settings.read(SettingsService.subtitleItalic),
  anchorToScreen: settings.read(SettingsService.subtitleAnchorToScreen),
);
