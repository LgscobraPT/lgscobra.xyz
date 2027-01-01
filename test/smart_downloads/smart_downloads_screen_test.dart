import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/models/download_models.dart';
import 'package:plezy/providers/download_provider.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/screens/downloads/smart/smart_downloads_card.dart';
import 'package:plezy/screens/downloads/smart/smart_downloads_screen.dart';
import 'package:plezy/screens/downloads/smart/smart_episode_tile.dart';
import 'package:plezy/screens/downloads/smart/space_line.dart';
import 'package:plezy/services/download_manager_service.dart';
import 'package:plezy/services/download_storage_service.dart';
import 'package:plezy/services/multi_server_manager.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/storage_service.dart';
import 'package:plezy/smart_downloads/smart_downloads.dart';
import 'package:provider/provider.dart';

import '../test_helpers/multi_server_fixtures.dart';
import '../test_helpers/prefs.dart';
import '../test_helpers/theme.dart';
import 'fakes.dart';

void main() {
  late FakeEpisodeServer server;
  late FakeShelf shelf;
  late SmartDownloads smart;
  late DownloadProvider downloads;
  late MultiServerProvider servers;
  late SmartLine line;

  setUp(() async {
    resetSharedPreferencesForTest();
    await SettingsService.getInstance();
    server = FakeEpisodeServer()
      ..watchedOf['Dark'] = 3
      ..watchedOf['Lost'] = 7;
    shelf = FakeShelf();
    line = SmartLine.wifi;
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final manager = DownloadManagerService(
      database: db,
      storageService: DownloadStorageService.instance,
      clientResolver: (serverId, {clientScopeId}) => null,
      downloadsSupportedOverride: false,
    )..recoveryFuture = Future<void>.value();
    downloads = DownloadProvider.forTesting(downloadManager: manager, database: db);
    servers = testMultiServerProvider(MultiServerManager());
    smart = SmartDownloads(
      profileId: 'viewer-1',
      prefs: (await StorageService.getInstance()).prefs,
      shelf: shelf,
      source: () => server,
      line: () => line,
      isWatching: () => false,
    );
    addTearDown(() async {
      smart.dispose();
      downloads.dispose();
      manager.dispose();
      await db.close();
    });
  });

  /// Shows in the app what the shelf holds.
  void show() => downloads.debugSeedState(
    downloads: {...shelf.downloads},
    metadata: {
      for (final key in shelf.downloads.keys)
        if (key.split(':').last.split('-') case [final series, final number])
          key: server.episode(series, int.parse(number)).copyWith(durationMs: 50 * 60 * 1000),
    },
  );

  Future<void> open(WidgetTester tester, Widget page) async {
    tester.view
      ..physicalSize = const Size(412, 915)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: smart),
          ChangeNotifierProvider.value(value: downloads),
          ChangeNotifierProvider.value(value: servers),
        ],
        child: MaterialApp(
          theme: ThemeData(extensions: const [testMonoTokens]),
          // The pictures on the belt never come to rest.
          builder: (context, child) =>
              MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
          home: page,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  const card = Scaffold(body: SmartDownloadsCard());

  testWidgets('the card offers them until someone says no', (tester) async {
    await open(tester, card);
    expect(find.text('Your next episodes, with you'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(find.text('Your next episodes, with you'), findsNothing);
    expect(smart.isOn, isFalse);
  });

  testWidgets('one press turns them on and shows them coming', (tester) async {
    await open(tester, card);
    await tester.tap(find.text('Turn on'));
    await tester.pumpAndSettle();
    expect(smart.isOn, isTrue);
    expect(shelf.names, hasLength(6));
    expect(find.byType(SmartDownloadsScreen), findsOneWidget);
  });

  testWidgets('says what is ready and how long it lasts', (tester) async {
    await smart.turnOn();
    shelf
      ..put('Dark-4')
      ..put('Lost-8')
      ..put('Dark-5', DownloadStatus.downloading);
    shelf.downloads['server:Dark-5'] = shelf.downloads['server:Dark-5']!.copyWith(progress: 42);
    show();
    await open(tester, card);
    expect(find.text('2 episodes ready'), findsOneWidget);
    expect(find.textContaining('1h 40m'), findsOneWidget);

    await tester.tap(find.text('2 episodes ready'));
    await tester.pumpAndSettle();
    expect(find.text('Dark'), findsOneWidget);
    expect(find.text('Lost'), findsOneWidget);
    expect(find.text('42%'), findsOneWidget);
    expect(find.text('Next in line'), findsWidgets);
    expect(find.text('2.4 GB of 10 GB'), findsOneWidget);
    expect(tester.widget<SpaceLine>(find.byType(SpaceLine)).episodes, hasLength(6));
    final pieces = find.descendant(of: find.byType(SpaceLine), matching: find.byType(DecoratedBox));
    expect(tester.getSize(pieces.first).height, 8);
    expect(tester.getSize(pieces.first).width, greaterThan(20));
    expect(tester.takeException(), isNull);
  });

  testWidgets('without Wi-Fi it says what it waits for', (tester) async {
    await smart.turnOn();
    shelf.put('Dark-4');
    line = SmartLine.mobile;
    await smart.check();
    show();
    await open(tester, const SmartDownloadsScreen());
    expect(find.text('The rest comes on Wi-Fi.'), findsOneWidget);
    expect(find.text('Waits for Wi-Fi'), findsWidgets);
  });

  testWidgets('says that they come with Wi-Fi while none is here', (tester) async {
    line = SmartLine.mobile;
    await smart.turnOn();
    show();
    await open(tester, const SmartDownloadsScreen());
    expect(find.text('Your next episodes are on their way'), findsOneWidget);
    expect(find.text('They come as soon as there is Wi-Fi.'), findsOneWidget);
  });

  testWidgets('an episode can be kept for good', (tester) async {
    await smart.turnOn();
    shelf.finishAll();
    show();
    await open(tester, const SmartDownloadsScreen());
    await tester.longPress(
      find.descendant(of: find.byType(SmartEpisodeTile).first, matching: find.byType(GestureDetector)).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep it'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(smart.held, isNot(contains('server:Dark-4')));
    expect(shelf.names, contains('Dark-4'));
  });

  testWidgets('off, it offers to delete what is still here', (tester) async {
    await smart.turnOn();
    shelf.finishAll();
    show();
    await open(tester, const SmartDownloadsScreen());
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(smart.isOn, isFalse);
    await tester.scrollUntilVisible(find.text('Delete them'), 200);
    expect(find.text('6 episodes are still here (6.0 GB)'), findsOneWidget);
    await tester.tap(find.text('Delete them'));
    await tester.pumpAndSettle();
    expect(shelf.names, isEmpty);
    expect(find.text('Delete them'), findsNothing);
  });

  testWidgets('reads well in large letters', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await smart.turnOn();
    shelf.finishAll();
    show();
    await open(tester, const SmartDownloadsScreen());
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -1500));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
