import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/models/download_models.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/smart_downloads/smart_downloads.dart';

import '../test_helpers/prefs.dart';
import 'fakes.dart';

const gigabyte = SmartDownloads.gigabyte;

void main() {
  late FakeEpisodeServer server;
  late FakeShelf shelf;
  late SmartLine line;
  late bool watching;
  late DateTime now;

  setUp(() {
    resetSharedPreferencesForTest();
    server = FakeEpisodeServer()
      ..watchedOf['dark'] = 3
      ..watchedOf['lost'] = 7;
    shelf = FakeShelf();
    line = SmartLine.wifi;
    watching = false;
    now = DateTime(2027);
  });

  Future<SmartDownloads> open({String profile = 'viewer-1'}) async => SmartDownloads(
    profileId: profile,
    prefs: (await StorageService.getInstance()).prefs,
    shelf: shelf,
    source: () => server,
    line: () => line,
    isWatching: () => watching,
    now: () => now,
  );

  test('does nothing until someone turns it on', () async {
    final smart = await open();
    await smart.check();
    expect(shelf.downloads, isEmpty);
  });

  test('every series gets its next episode before any gets a second', () async {
    final smart = await open();
    await smart.turnOn();
    expect(shelf.names, ['dark-4', 'lost-8', 'dark-5', 'lost-9', 'dark-6', 'lost-10']);
    expect(smart.hold, SmartHold.nothing);
  });

  test('a watched episode goes and the next one comes', () async {
    final smart = await open();
    await smart.turnOn();
    shelf
      ..finishAll()
      ..log.clear();
    server.watchedOf['dark'] = 4;
    await smart.check();
    expect(shelf.log, ['remove dark-4', 'fetch dark-7']);
  });

  test('an episode downloaded by hand is never deleted', () async {
    shelf
      ..put('dark-4')
      ..put('dark-2')
      ..put('film');
    final smart = await open();
    await smart.turnOn();
    expect(shelf.names.where((name) => name.startsWith('dark')), ['dark-4', 'dark-2', 'dark-5', 'dark-6']);
    shelf.finishAll();
    server.watchedOf['dark'] = 20;
    await smart.check();
    await smart.clear();
    expect(shelf.names, ['dark-4', 'dark-2', 'film']);
  });

  test('an episode asked for by hand after it came is theirs from then on', () async {
    final smart = await open();
    await smart.turnOn();
    shelf
      ..finishAll()
      ..askFor('dark-4');
    await smart.keep('server:lost-8');
    server.watchedOf
      ..['dark'] = 20
      ..['lost'] = 20;
    await smart.check();
    expect(shelf.names, ['dark-4', 'lost-8']);
  });

  test('knows its own episodes after the app was closed', () async {
    await (await open()).turnOn();
    shelf
      ..finishAll()
      ..put('dark-1');
    server.watchedOf['dark'] = 5;
    await (await open()).check();
    expect(shelf.names.where((name) => name.startsWith('dark')), ['dark-6', 'dark-1', 'dark-7', 'dark-8']);
  });

  test('another profile does not touch them', () async {
    await (await open()).turnOn();
    shelf.finishAll();
    server.watchedOf['dark'] = 20;
    final other = await open(profile: 'viewer-2');
    await other.turnOn();
    expect(shelf.names, containsAll(['dark-4', 'dark-5', 'dark-6']));
  });

  test('an episode thrown out by hand does not come back', () async {
    final smart = await open();
    await smart.turnOn();
    shelf.deleteByHand('dark-5');
    await smart.check();
    expect(shelf.names, isNot(contains('dark-5')));
    expect(shelf.names, isNot(contains('dark-7')), reason: 'nothing takes its place either');
    await (await open()).check();
    expect(shelf.names, isNot(contains('dark-5')));
  });

  test('a server that lost a library deletes nothing', () async {
    final smart = await open();
    await smart.turnOn();
    shelf.finishAll();
    server.gone.add('dark');
    await smart.check();
    now = now.add(const Duration(days: 10));
    await smart.check();
    expect(shelf.names, containsAll(['dark-4', 'dark-5', 'dark-6']));
  });

  test('a server that does not answer deletes nothing', () async {
    final smart = await open();
    await smart.turnOn();
    shelf
      ..finishAll()
      ..log.clear();
    server.down = true;
    await smart.check();
    expect(shelf.log, isEmpty);
    expect(smart.hold, SmartHold.server);
  });

  test('a list of downloads that is not complete leads to nothing', () async {
    final smart = await open();
    await smart.turnOn();
    shelf
      ..downloads.clear()
      ..log.clear()
      ..isLoaded = false;
    await smart.check();
    expect(shelf.log, isEmpty);

    // It got lost while the server was answering.
    shelf.isLoaded = true;
    server.slow = Completer();
    final check = smart.check();
    await pumpEventQueue();
    shelf.isLoaded = false;
    server.slow!.complete();
    await check;
    expect(shelf.log, isEmpty);
  });

  test('stays within the space it may use, without gaps', () async {
    final smart = await open();
    await smart.setLimit(5);
    await smart.turnOn();
    expect(shelf.names, ['dark-4', 'lost-8', 'dark-5', 'lost-9', 'dark-6']);
    expect(smart.hold, SmartHold.limit);
    shelf.log.clear();
    await smart.check();
    expect(shelf.log, isEmpty, reason: 'nothing may come and go in turns');
  });

  test('less space takes the farthest episodes away first', () async {
    server.size = 2 * gigabyte;
    final smart = await open();
    await smart.setLimit(20);
    await smart.turnOn();
    shelf.finishAll();
    await smart.setLimit(5);
    expect(shelf.names, ['dark-4', 'lost-8']);
  });

  test('leaves the phone some room', () async {
    shelf.free = 5 * gigabyte;
    final smart = await open();
    await smart.turnOn();
    expect(shelf.names, ['dark-4', 'lost-8', 'dark-5']);
    expect(smart.hold, SmartHold.device);
  });

  test('goes on with nothing while a full phone stopped all downloads', () async {
    shelf.stoppedForSpace = true;
    final smart = await open();
    await smart.turnOn();
    expect(shelf.log, isEmpty);
    expect(smart.hold, SmartHold.device);
  });

  test('waits for Wi-Fi, and steps aside for other downloads meanwhile', () async {
    final smart = await open();
    await smart.turnOn();
    shelf
      ..put('dark-4')
      ..put('lost-8', DownloadStatus.downloading)
      ..put('mine', DownloadStatus.queued)
      ..log.clear();
    line = SmartLine.mobile;
    await smart.check();
    expect(shelf.log, ['pause lost-8', 'pause dark-5', 'pause lost-9', 'pause dark-6', 'pause lost-10']);
    expect(smart.hold, SmartHold.wifi);

    // This one was paused by hand before, and stays paused.
    shelf.log.clear();
    line = SmartLine.wifi;
    await smart.check();
    expect(shelf.log, ['resume lost-8', 'resume dark-5', 'resume lost-9', 'resume dark-6', 'resume lost-10']);
  });

  test('one asked for while it waits comes at once', () async {
    final smart = await open();
    await smart.turnOn();
    line = SmartLine.mobile;
    await smart.check();
    shelf
      ..log.clear()
      ..askFor('dark-5');
    await smart.check();
    expect(shelf.log, ['start over dark-5']);
    expect(smart.held, isNot(contains('server:dark-5')));
  });

  test('a download paused by hand stays paused', () async {
    final smart = await open();
    await smart.turnOn();
    shelf
      ..put('dark-4', DownloadStatus.paused)
      ..log.clear();
    await smart.check();
    expect(shelf.log, isEmpty);
  });

  test('uses mobile data once it may', () async {
    line = SmartLine.mobile;
    final smart = await open();
    await smart.turnOn();
    expect(shelf.names, isEmpty);
    await smart.setMobileData(true);
    expect(shelf.names, hasLength(6));
  });

  test('leaves everything as it is while something plays', () async {
    final smart = await open();
    await smart.turnOn();
    shelf
      ..finishAll()
      ..log.clear();
    server.watchedOf['dark'] = 4;
    watching = true;
    await smart.check();
    expect(shelf.log, isEmpty);
    watching = false;
    await smart.check();
    expect(shelf.log, ['remove dark-4', 'fetch dark-7']);
  });

  test('a failed download is tried again after some hours', () async {
    final smart = await open();
    await smart.turnOn();
    shelf
      ..finishAll()
      ..put('dark-4', DownloadStatus.failed)
      ..log.clear();
    await smart.check();
    await smart.check();
    expect(shelf.log, ['retry dark-4']);
    shelf.put('dark-4', DownloadStatus.failed);
    now = now.add(const Duration(hours: 4));
    await smart.check();
    expect(shelf.log, ['retry dark-4', 'retry dark-4']);
  });

  test('a series with its own rule is left to that rule', () async {
    final smart = await open();
    shelf.ruled.add('dark');
    await smart.turnOn();
    expect(shelf.names, ['lost-8', 'lost-9', 'lost-10']);
    expect(smart.series.map((one) => one.id), ['lost']);
  });

  test('a series left out loses its episodes and comes back when asked', () async {
    final smart = await open();
    await smart.turnOn();
    shelf.finishAll();
    await smart.leaveOut(smart.series.first);
    expect(shelf.names, ['lost-8', 'lost-9', 'lost-10']);
    expect(smart.leftOut, {'dark': 'dark'});
    await smart.takeIn('dark');
    expect(shelf.names, hasLength(6));
  });

  test('off keeps what is ready and drops what is on its way', () async {
    final smart = await open();
    await smart.turnOn();
    shelf
      ..put('dark-4')
      ..put('lost-8');
    await smart.turnOff();
    expect(shelf.names, ['dark-4', 'lost-8']);
    server.watchedOf['dark'] = 20;
    await smart.check();
    expect(shelf.names, ['dark-4', 'lost-8']);
    await smart.clear();
    expect(shelf.names, isEmpty);
  });

  test('tells the downloader which episodes are its own', () async {
    final prefs = (await StorageService.getInstance()).prefs;
    final all = SmartDownloadsOfAll(() => prefs);
    expect(all.waitForWifi, isFalse);
    final smart = await open();
    await smart.turnOn();
    expect(all.contains('server:dark-4'), isTrue);
    expect(all.contains('server:mine'), isFalse);
    expect(all.waitForWifi, isTrue);
    await smart.setMobileData(true);
    expect(all.waitForWifi, isFalse);
    await SmartDownloads.forget(prefs, 'viewer-1');
    expect(all.contains('server:dark-4'), isFalse);
  });
}
