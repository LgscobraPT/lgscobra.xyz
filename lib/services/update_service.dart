import 'dart:async';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../utils/app_logger.dart';
import '../utils/app_version.dart';
import '../utils/media_server_http_client.dart';
import 'app_exit_service.dart';

/// A release newer than the running app, and the file that installs it here.
@immutable
class AppUpdate {
  const AppUpdate({
    required this.version,
    required this.currentVersion,
    required this.page,
    required this.fileName,
    required this.download,
    required this.sha256,
  });

  final String version;
  final String currentVersion;

  /// Where GitHub tells what changed.
  final Uri page;
  final String fileName;
  final Uri download;
  final String sha256;
}

/// Finds new releases of the app on GitHub and installs them.
abstract final class UpdateService {
  /// Set for builds of other branches than main. They carry the number of the
  /// version they lead up to, and may lack what it ended up with.
  static const isTestBuild = bool.fromEnvironment('TEST_BUILD');

  static const repository = 'LgscobraPT/lgscobra.xyz';

  /// Where someone without the app gets it.
  static const downloadPage = 'https://github.com/$repository/releases/latest';
  static const _channel = MethodChannel('com.plezy/updates');

  /// The release file for this device, or null where the app cannot replace
  /// itself: other systems, and a copy that no installer put here.
  static final String? _fileName = switch (Abi.current()) {
    Abi.windowsX64 =>
      File(p.join(p.dirname(Platform.resolvedExecutable), 'unins000.exe')).existsSync() ? 'lgscobra-setup.exe' : null,
    Abi.androidArm64 => 'lgscobra-android.apk',
    Abi.androidArm => 'lgscobra-android-older-phones.apk',
    _ => null,
  };

  static bool get isSupported => _fileName != null;

  /// The newest release, if it is newer than this app, or the finished version
  /// of this test build, and has a file for this device. Throws when GitHub cannot be asked, which is not the same as
  /// being up to date.
  static Future<AppUpdate?> check({
    MediaServerHttpClient? client,
    @visibleForTesting String? fileNameForTesting,
    @visibleForTesting bool testBuild = isTestBuild,
  }) async {
    final fileName = fileNameForTesting ?? _fileName;
    if (fileName == null) return null;
    final current = (await AppVersion.current()).version;
    if (current == null) throw StateError('App version unknown');

    final response = await (client ?? httpClient).get(
      'https://api.github.com/repos/$repository/releases/latest',
      headers: {'Accept': 'application/vnd.github+json'},
    );
    if (response.statusCode != 200) throw StateError('Release check returned HTTP ${response.statusCode}');

    final release = response.data as Map<String, dynamic>;
    final version = (release['tag_name'] as String).replaceFirst(RegExp('^v'), '');
    final finished = testBuild && !isNewer(current, than: version);
    if (!finished && !isNewer(version, than: current)) return null;

    // A release can be out before every device's file is in it.
    for (final asset in (release['assets'] as List).cast<Map<String, dynamic>>()) {
      final digest = asset['digest'];
      if (asset['name'] != fileName || digest is! String || !digest.startsWith('sha256:')) continue;
      return AppUpdate(
        version: version,
        currentVersion: current,
        page: Uri.parse(release['html_url'] as String),
        fileName: fileName,
        download: Uri.parse(asset['browser_download_url'] as String),
        sha256: digest.substring('sha256:'.length),
      );
    }
    return null;
  }

  /// [check] for the start of the app, where a failure is nobody's concern.
  static Future<AppUpdate?> checkOnStartup() async {
    if (!isSupported) return null;
    try {
      final downloads = await _downloads();
      if (await downloads.exists()) await downloads.delete(recursive: true);
      return await check();
    } catch (error, stackTrace) {
      appLogger.w('Update check failed', error: error, stackTrace: stackTrace);
      return null;
    }
  }

  /// Fetches [update] and starts its installer. On Windows that works unseen:
  /// the app closes once the new one is unpacked, and the installer opens that.
  /// Android asks before it installs anything.
  static Future<void> install(
    AppUpdate update, {
    required void Function(double progress) onProgress,
    AbortController? abort,
  }) async {
    final file = await fetch(update, into: await _downloads(), onProgress: onProgress, abort: abort);
    if (Platform.isAndroid) {
      await _channel.invokeMethod<void>('install', {'path': file.path});
      return;
    }
    await unpack(file);
    await AppExitService.requestExit();
  }

  /// Starts [installer] and waits until it needs the app out of the way, which
  /// it tells with a file next to it. Throws when it gives up before that.
  @visibleForTesting
  static Future<void> unpack(File installer) async {
    final sign = File(p.join(installer.parent.path, 'unpacked'));
    if (await sign.exists()) await sign.delete();
    final setup = await Process.start(installer.path, const [
      '/VERYSILENT',
      '/SUPPRESSMSGBOXES',
      '/NORESTART',
      '/CLOSEAPPLICATIONS',
      '/relaunch=yes',
    ]);
    int? exitCode;
    unawaited(setup.exitCode.then((code) => exitCode = code));
    while (!await sign.exists()) {
      if (exitCode != null) throw ProcessException(installer.path, const [], 'Nothing was installed', exitCode!);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  static Future<Directory> _downloads() async => Directory(p.join((await getTemporaryDirectory()).path, 'updates'));

  /// Downloads [update]'s file and makes sure it arrived as it was released.
  @visibleForTesting
  static Future<File> fetch(
    AppUpdate update, {
    required Directory into,
    required void Function(double progress) onProgress,
    AbortController? abort,
    http.Client? client,
  }) async {
    await into.create(recursive: true);
    final file = File(p.join(into.path, update.fileName));
    final request = http.AbortableRequest('GET', update.download, abortTrigger: abort?.trigger);
    final response = await (client ?? httpClient.inner).send(request);
    if (response.statusCode != 200) throw HttpException('HTTP ${response.statusCode}', uri: update.download);

    final sink = file.openWrite();
    try {
      final total = response.contentLength;
      var received = 0;
      await sink.addStream(
        response.stream.map((chunk) {
          received += chunk.length;
          if (total != null && total > 0) onProgress(received / total);
          return chunk;
        }),
      );
    } finally {
      await sink.close();
    }

    final actual = await sha256.bind(file.openRead()).first;
    if ('$actual' != update.sha256) {
      await file.delete();
      throw FileSystemException('The download is damaged', file.path);
    }
    return file;
  }

  /// Compares versions such as 2.27.0, part by part.
  @visibleForTesting
  static bool isNewer(String version, {required String than}) {
    List<int> parts(String version) => [
      for (final part in version.split(RegExp('[+-]')).first.split('.')) int.tryParse(part) ?? 0,
    ];
    final a = parts(version);
    final b = parts(than);
    for (var i = 0; i < a.length || i < b.length; i++) {
      final difference = (i < a.length ? a[i] : 0) - (i < b.length ? b[i] : 0);
      if (difference != 0) return difference > 0;
    }
    return false;
  }
}
