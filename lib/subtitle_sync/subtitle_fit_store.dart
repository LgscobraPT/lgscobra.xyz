import '../models/player_setting_scope.dart';
import '../services/settings_service.dart';
import 'subtitle_fit.dart';

/// Remembers how the subtitles of each file were lined up, on this device.
///
/// Apart from the delays set by hand, which can count for a whole series or for
/// everything: how far off a file is says nothing about the next one.
abstract final class SubtitleFitStore {
  static const int _most = 400;

  static SubtitleFit? read(String key) =>
      SubtitleFit.fromJson(SettingsService.instance.read(SettingsService.subtitleFits)[key]);

  static Future<void> write(String key, SubtitleFit fit) async {
    final settings = SettingsService.instance;
    // Whoever asked for delays not to be saved gets that here too.
    if (settings.read(SettingsService.syncOffsetScope) == PlayerSettingScope.off) return;
    final fits = Map<String, dynamic>.of(settings.read(SettingsService.subtitleFits))
      // Last in again, so that the first ones are the oldest.
      ..remove(key)
      ..[key] = fit.toJson();
    while (fits.length > _most) {
      fits.remove(fits.keys.first);
    }
    await settings.write(SettingsService.subtitleFits, fits);
  }

  static Future<void> forget(String key) async {
    final settings = SettingsService.instance;
    final fits = Map<String, dynamic>.of(settings.read(SettingsService.subtitleFits));
    if (fits.remove(key) != null) await settings.write(SettingsService.subtitleFits, fits);
  }
}
