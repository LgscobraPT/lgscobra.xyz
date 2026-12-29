import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../connection/connection.dart';
import '../i18n/strings.g.dart';
import '../media/ids.dart';
import '../profiles/profile.dart';
import '../services/base_shared_preferences_service.dart';
import '../services/credential_vault.dart';
import '../services/deep_links/deep_link.dart';
import '../services/jellyfin_client.dart';
import '../services/settings_service.dart';
import '../utils/app_logger.dart';
import '../watchlist/library_titles.dart';
import '../watchlist/watchlist.dart';
import 'episode_alerts.dart';
import 'system_notices.dart';

/// The names in [alerts], for one line about all of them.
String summaryOf(List<EpisodeAlert> alerts) => '${t.alerts.several}: ${alerts.map((alert) => alert.title).join(', ')}';

/// Notifications of the system for [alerts]. For a [private] profile, one
/// behind a PIN, they name no titles.
Future<void> notifyOf(
  List<EpisodeAlert> alerts, {
  required DeepLink Function(EpisodeAlert alert) linkTo,
  required bool private,
}) async {
  if (private || alerts.length > 3) {
    await SystemNotices.show(
      title: t.alerts.several,
      body: private
          ? t.alerts.episodes(n: alerts.fold(0, (sum, alert) => sum + alert.count))
          : alerts.map((alert) => alert.title).join(', '),
      link: linkTo(alerts.first).toUri(),
    );
    return;
  }
  for (final alert in alerts) {
    await SystemNotices.show(title: alert.title, body: alert.text, link: linkTo(alert).toUri());
  }
}

/// The check while the app is closed, on Android. It runs without the app's
/// database and profiles, so [plan] leaves it what it needs: the connection of
/// the profile that was open last.
abstract final class BackgroundCheck {
  static const _planKey = 'episode_check_plan';
  static const _askedKey = 'episode_check_asked';

  static Future<void> plan(
    SharedPreferencesWithCache prefs, {
    required Profile profile,
    required JellyfinConnection connection,
  }) async {
    if (!SystemNotices.worksInBackground) return;
    await prefs.setString(
      _planKey,
      jsonEncode({
        'profile': profile.id,
        'private': profile.isPinProtected,
        'connection': connection.id,
        'config': await CredentialVault.protectConnectionConfig('jellyfin', connection.toConfigJson()),
      }),
    );
    await SystemNotices.setBackgroundChecks(true);
    if (prefs.getBool(_askedKey) ?? false) return;
    await prefs.setBool(_askedKey, true);
    await SystemNotices.askPermission();
  }

  static Future<void> stop(SharedPreferencesWithCache prefs) async {
    await prefs.remove(_planKey);
    await SystemNotices.setBackgroundChecks(false);
  }

  /// After [profileId] is gone from this device.
  static Future<void> forget(SharedPreferencesWithCache prefs, String profileId) async {
    if (_read(prefs)?['profile'] == profileId) await stop(prefs);
  }

  static Map<String, dynamic>? _read(SharedPreferencesWithCache prefs) {
    final plan = prefs.getString(_planKey);
    return plan == null ? null : jsonDecode(plan) as Map<String, dynamic>;
  }

  static Future<void> run() async {
    final prefs = await BaseSharedPreferencesService.sharedCache();
    final plan = _read(prefs);
    final settings = await SettingsService.getInstance();
    if (plan == null || !settings.read(SettingsService.episodeAlerts)) return;
    await LocaleSettings.setLocale(settings.read(SettingsService.appLocale));

    final (:config, migrated: _) = await CredentialVault.revealConnectionConfig(
      'jellyfin',
      plan['config'] as Map<String, dynamic>,
    );
    final connection = JellyfinConnection.fromConfigJson(
      id: plan['connection'] as String,
      json: config,
      createdAt: DateTime.now(),
    );
    if (connection.accessToken.isEmpty) return;
    final profileId = plan['profile'] as String;
    final client = await JellyfinClient.create(connection);
    final list = Watchlist(profileId: profileId, prefs: prefs, store: () => client);
    final alerts = EpisodeAlerts(profileId: profileId, prefs: prefs);
    try {
      // Changes made on another device count here too.
      await list.sync();
      final library = LibraryTitles(await client.fetchLibraryTitles());
      final found = await alerts.check(wanted: list.entries, library: library, source: client);
      appLogger.i('Episode check in the background: ${found.length} series with news');
      if (found.isEmpty) return;
      await notifyOf(
        found,
        linkTo: (alert) =>
            TitleLink(serverId: ServerId(connection.serverMachineId), itemId: alert.seriesId, profile: profileId),
        private: plan['private'] == true,
      );
    } finally {
      list.dispose();
      alerts.dispose();
      client.close();
    }
  }
}
