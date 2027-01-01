import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/media/download_resolution.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/models/download_models.dart';
import 'package:plezy/services/download_manager_service.dart';
import 'package:plezy/services/download_storage_service.dart';
import 'package:plezy/services/jellyfin_api_cache.dart';
import 'package:plezy/services/plex_api_cache.dart';
import 'package:plezy/services/settings_service.dart';

import '../test_helpers/io_fakes.dart';
import '../test_helpers/media_items.dart';
import '../test_helpers/prefs.dart';

/// The queue of a computer with the real downloader and a server on this
/// machine that can hang up in the middle of a file.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const size = 4 * 1024 * 1024;
  const chunk = 64 * 1024;

  final storage = _MemoryStorage();
  late AppDatabase db;
  late ServerSocket server;
  late DownloadManagerService manager;
  late _Client client;

  /// Every request for a file, as its name and where it starts.
  late List<(String, int)> asked;
  late List<DownloadProgress> shown;

  /// Files the server hangs up on once, half way through.
  late Set<String> cutOnce;

  /// How many requests after that get no answer at all.
  late int unanswered;

  setUpAll(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    // What Windows says behind some VPNs, while the connection works.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/connectivity'),
      (call) async => call.method == 'check' ? ['none'] : null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/connectivity_status'),
      (call) async => null,
    );
    // Otherwise it keeps its records through plugins, which tests have not.
    FileDownloader(persistentStorage: storage);
  });

  tearDownAll(() => debugDefaultTargetPlatformOverride = null);

  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    DownloadStorageService.resetForTesting();
    final root = await Directory.systemTemp.createTemp('download_line_drop_test_');
    addTearDown(() => root.delete(recursive: true));
    PathProviderPlatform.instance = FakePathProvider(root);
    db = AppDatabase.forTesting(NativeDatabase.memory());
    PlexApiCache.initialize(db);
    JellyfinApiCache.initialize(db);
    final settings = await SettingsService.getInstance();
    await settings.write(SettingsService.customDownloadPath, root.path);
    await settings.write(SettingsService.customDownloadPathType, 'file');
    await DownloadStorageService.instance.initialize(settings);

    asked = [];
    shown = [];
    cutOnce = {};
    unanswered = 0;
    server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((socket) {
      var head = '';
      socket.listen((bytes) async {
        head += String.fromCharCodes(bytes);
        if (!head.endsWith('\r\n\r\n')) return;
        final name = RegExp(r'GET /(\w+)').firstMatch(head)!.group(1)!;
        final range = RegExp(r'range: bytes=(\d+)', caseSensitive: false).firstMatch(head)?.group(1);
        final from = int.parse(range ?? '0');
        asked.add((name, from));
        if (!cutOnce.contains(name) && unanswered > 0) {
          unanswered--;
          socket.destroy();
          return;
        }
        socket.write(
          'HTTP/1.1 ${range == null ? '200 OK' : '206 Partial Content'}\r\n'
          'accept-ranges: bytes\r\n'
          'content-length: ${size - from}\r\n'
          '${range == null ? '' : 'content-range: bytes $from-${size - 1}/$size\r\n'}'
          'connection: close\r\n\r\n',
        );
        final end = cutOnce.remove(name) ? size ~/ 2 : size;
        try {
          for (var sent = from; sent < end; sent += chunk) {
            socket.add(Uint8List(chunk));
            await socket.flush();
            await Future<void>.delayed(const Duration(milliseconds: 15));
          }
        } on IOException {
          // The app stopped asking.
        }
        socket.destroy();
      }, onError: (_) {});
    });

    client = _Client('http://127.0.0.1:${server.port}');
    manager = DownloadManagerService(
      database: db,
      storageService: DownloadStorageService.instance,
      clientResolver: (serverId, {clientScopeId}) => client,
      downloadsSupportedOverride: true,
      resumeStorageOverride: storage,
    );
    manager.progressStream.listen(shown.add);
  });

  tearDown(() async {
    manager.dispose();
    await server.close();
    await db.close();
  });

  Future<void> queue(List<String> names) async {
    for (final name in names) {
      await manager.queueDownload(
        metadata: client.item(name),
        client: client,
        downloadArtwork: false,
        downloadSubtitles: false,
      );
    }
  }

  Future<void> until(String what, bool Function() isSo) async {
    final clock = Stopwatch()..start();
    while (!isSo()) {
      if (clock.elapsed > const Duration(seconds: 25)) fail('Waited in vain for $what; asked for: $asked');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  bool isDone(String name) => shown.any((p) => p.globalKey == 'srv:$name' && p.status == DownloadStatus.completed);

  test('a file whose connection dropped goes on where it was, before the next one', () async {
    cutOnce.add('ep1');
    await queue(['ep1', 'ep2']);
    await until('both files', () => isDone('ep1') && isDone('ep2'));

    expect([for (final (name, _) in asked) name], ['ep1', 'ep1', 'ep2']);
    expect(asked[1].$2, greaterThan(0), reason: 'what was there already is kept');

    final ep1 = shown.where((p) => p.globalKey == 'srv:ep1').toList();
    final lost = ep1.indexWhere((p) => p.isReconnecting);
    expect(lost, isNot(-1), reason: 'the row says that the connection was lost');
    expect(ep1[lost].status, DownloadStatus.downloading);
    expect(ep1[lost].speed, 0);
    expect(ep1[lost].progress, greaterThan(0));
    expect(ep1.skip(lost).any((p) => p.status == DownloadStatus.downloading && !p.isReconnecting), isTrue);
    expect(ep1.last.isReconnecting, isFalse);
  });

  test('a try that does not get through does not cost what is there already', () async {
    cutOnce.add('ep6');
    unanswered = 1;
    await queue(['ep6']);
    await until('the file', () => isDone('ep6'));

    expect(asked, hasLength(3));
    expect(asked[1].$2, greaterThan(0));
    expect(asked[2], asked[1]);
    final halfWay = shown.indexWhere((p) => p.isReconnecting);
    expect(
      shown.skip(halfWay).every((p) => p.progress >= shown[halfWay].progress),
      isTrue,
      reason: 'the row never jumps back',
    );
  });

  test('a server that does not go on with a file gets to start it over', () async {
    cutOnce.add('ep7');
    unanswered = 2;
    await queue(['ep7']);
    await until('the file', () => isDone('ep7'));

    expect([for (final (_, from) in asked) from > 0], [false, true, true, false]);
  });

  test('pausing or deleting the running download lets the next one start', () async {
    await queue(['ep3', 'ep4', 'ep5']);
    await until('the first file to start', () => asked.length == 1);
    await manager.pauseDownload('srv:ep3');
    await until('the second file to start', () => asked.length == 2);
    await manager.deleteDownload('srv:ep4');
    await until('the third file', () => isDone('ep5'));

    expect([for (final (name, _) in asked) name], ['ep3', 'ep4', 'ep5']);

    await manager.resumeDownload('srv:ep3', client);
    await until('the paused file', () => isDone('ep3'));
  });
}

class _Client implements MediaServerClient {
  _Client(this.address);

  final String address;

  MediaItem item(String id) => testMediaItem(id: id, title: id, year: 2020).copyWith(serverId: serverId);

  @override
  ServerId get serverId => ServerId('srv');

  @override
  String? get serverName => 'Server';

  @override
  MediaBackend get backend => MediaBackend.plex;

  @override
  Future<HealthStatus> checkHealth() async => HealthStatus.online;

  @override
  Future<MediaItem?> fetchItem(String id) async => item(id);

  @override
  Future<DownloadResolution> resolveDownload(MediaItem item, {int mediaIndex = 0, String? mediaSourceId}) async =>
      DownloadResolution(videoUrl: '$address/${item.id}.mkv');

  @override
  List<DownloadArtworkSpec> resolveDownloadArtwork(MediaItem item) => const [];

  @override
  Future<PlaybackExtras> fetchPlaybackExtras(
    String itemId, {
    String? introPattern,
    String? creditsPattern,
    bool forceChapterFallback = false,
    bool forceRefresh = false,
  }) async => PlaybackExtras(chapters: const [], markers: const []);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MemoryStorage implements PersistentStorage {
  final _records = <String, TaskRecord>{};
  final _paused = <String, Task>{};
  final _resume = <String, ResumeData>{};

  @override
  Future<void> initialize() async {}

  @override
  (String, int) get currentDatabaseVersion => ('Memory', 1);

  @override
  Future<(String, int)> get storedDatabaseVersion async => ('Memory', 1);

  @override
  Future<void> storeTaskRecord(TaskRecord record) async => _records[record.taskId] = record;

  @override
  Future<TaskRecord?> retrieveTaskRecord(String taskId) async => _records[taskId];

  @override
  Future<List<TaskRecord>> retrieveAllTaskRecords() async => _records.values.toList();

  @override
  Future<void> removeTaskRecord(String? taskId) async => taskId == null ? _records.clear() : _records.remove(taskId);

  @override
  Future<void> storePausedTask(Task task) async => _paused[task.taskId] = task;

  @override
  Future<Task?> retrievePausedTask(String taskId) async => _paused[taskId];

  @override
  Future<List<Task>> retrieveAllPausedTasks() async => _paused.values.toList();

  @override
  Future<void> removePausedTask(String? taskId) async => taskId == null ? _paused.clear() : _paused.remove(taskId);

  @override
  Future<void> storeResumeData(ResumeData data) async => _resume[data.taskId] = data;

  @override
  Future<ResumeData?> retrieveResumeData(String taskId) async => _resume[taskId];

  @override
  Future<List<ResumeData>> retrieveAllResumeData() async => _resume.values.toList();

  @override
  Future<void> removeResumeData(String? taskId) async => taskId == null ? _resume.clear() : _resume.remove(taskId);
}
