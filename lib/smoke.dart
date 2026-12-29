// Temporary: proves the notifications on a real Windows and Android.
import 'dart:io';
import 'alerts/background_check.dart';
import 'alerts/episode_alerts.dart';
import 'alerts/system_notices.dart';
import 'connection/connection.dart';
import 'media/ids.dart';
import 'media/media_kind.dart';
import 'profiles/profile.dart';
import 'services/base_shared_preferences_service.dart';
import 'services/deep_links/deep_link.dart';
import 'services/jellyfin_client.dart';
import 'watchlist/library_titles.dart';
import 'watchlist/watchlist.dart';
import 'watchlist/watchlist_entry.dart';

Future<void> smoke() async {
  await Future<void>.delayed(const Duration(seconds: 15));
  try {
    if (Platform.isWindows) {
      await SystemNotices.show(
        title: 'Dark',
        body: 'New episode: S1 E5',
        link: TitleLink(serverId: ServerId('srv'), itemId: 'dark', profile: 'p1').toUri(),
      );
      smokeLog('shown');
      return;
    }
    const config = String.fromEnvironment('SMOKE');
    final [token, uid, machine] = config.split(',');
    final prefs = await BaseSharedPreferencesService.sharedCache();
    final connection = JellyfinConnection(
      id: 'c1',
      baseUrl: 'http://10.0.2.2:8096',
      serverName: 'test',
      serverMachineId: machine,
      userId: uid,
      userName: 'tester',
      accessToken: token,
      deviceId: 'emulator',
      createdAt: DateTime.now(),
    );
    final client = await JellyfinClient.create(connection);
    final list = Watchlist(profileId: 'p1', prefs: prefs, store: () => client);
    list.addAll([const WatchlistEntry(kind: MediaKind.show, title: 'Dark', year: 2017)]);
    await list.sync();
    final alerts = EpisodeAlerts(profileId: 'p1', prefs: prefs);
    final library = LibraryTitles(await client.fetchLibraryTitles());
    final found = await alerts.check(wanted: list.entries, library: library, source: client);
    await BackgroundCheck.stop(prefs);
    await BackgroundCheck.plan(
      prefs,
      profile: Profile.local(id: 'p1', displayName: 'P', createdAt: DateTime.now()),
      connection: connection,
    );
    smokeLog('planned, first look found ${found.length}, wanted ${list.entries.length}');
  } catch (error, stack) {
    smokeLog('FAILED $error $stack');
  }
}

void smokeLog(String line) {
  // ignore: avoid_print
  print('SMOKE $line');
  if (Platform.isWindows) File(r'C:\smoke\log.txt').writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
}
