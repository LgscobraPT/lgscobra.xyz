import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:plezy/services/update_service.dart';
import 'package:plezy/utils/media_server_http_client.dart';

void main() {
  PackageInfo.setMockInitialValues(
    appName: 'lgscobra.xyz',
    packageName: 'xyz.lgscobra.app',
    version: '2.27.0',
    buildNumber: '162',
    buildSignature: '',
  );

  final file = utf8.encode('the installer');
  final digest = '${sha256.convert(file)}';

  MediaServerHttpClient github(Object? release, {int status = 200, List<Uri>? asked}) => MediaServerHttpClient(
    client: MockClient((request) async {
      asked?.add(request.url);
      return http.Response(jsonEncode(release), status, headers: {'content-type': 'application/json'});
    }),
  );

  Map<String, Object?> release(String version, {String? name, Object? digest = 'sha256:abc'}) => {
    'tag_name': 'v$version',
    'html_url': 'https://github.com/LgscobraPT/lgscobra.xyz/releases/tag/v$version',
    'assets': [
      {'name': 'notes.txt', 'digest': 'sha256:no', 'browser_download_url': 'https://github.com/notes.txt'},
      {
        'name': name ?? 'lgscobra-setup.exe',
        'digest': digest,
        'browser_download_url': 'https://github.com/$version/setup',
      },
    ],
  };

  Future<AppUpdate?> check(MediaServerHttpClient client) =>
      UpdateService.check(client: client, fileNameForTesting: 'lgscobra-setup.exe');

  test('offers a newer release with the file for this device', () async {
    final asked = <Uri>[];
    final update = (await check(github(release('2.28.0', digest: 'sha256:$digest'), asked: asked)))!;
    expect(asked.single.toString(), 'https://api.github.com/repos/LgscobraPT/lgscobra.xyz/releases/latest');
    expect(update.version, '2.28.0');
    expect(update.currentVersion, '2.27.0');
    expect(update.page.path, endsWith('/releases/tag/v2.28.0'));
    expect(update.download.toString(), 'https://github.com/2.28.0/setup');
    expect(update.sha256, digest);
  });

  test('offers nothing that cannot be installed here', () async {
    expect(await check(github(release('2.27.0'))), isNull, reason: 'the running version');
    expect(await check(github(release('2.26.9'))), isNull, reason: 'an older one');
    expect(await check(github(release('2.28.0', name: 'lgscobra-android.apk'))), isNull, reason: 'other files only');
    expect(await check(github(release('2.28.0', digest: null))), isNull, reason: 'nothing to check the file with');
  });

  test('offers a test build the finished version of the same number', () async {
    Future<AppUpdate?> checkTestBuild(String released) => UpdateService.check(
      client: github(release(released, digest: 'sha256:$digest')),
      fileNameForTesting: 'lgscobra-setup.exe',
      testBuild: true,
    );
    expect((await checkTestBuild('2.27.0'))?.version, '2.27.0');
    expect((await checkTestBuild('2.28.0'))?.version, '2.28.0');
    expect(await checkTestBuild('2.26.9'), isNull, reason: 'an older one');
  });

  test('a failed check is not mistaken for being up to date', () async {
    await expectLater(check(github({'message': 'Not Found'}, status: 404)), throwsStateError);
  });

  test('compares versions by number, not by letter', () {
    expect(UpdateService.isNewer('2.100.0', than: '2.27.0'), isTrue);
    expect(UpdateService.isNewer('3', than: '2.99.9'), isTrue);
    expect(UpdateService.isNewer('2.27', than: '2.27.0+162'), isFalse);
    expect(UpdateService.isNewer('2.27.0', than: '2.27.1'), isFalse);
  });

  // The installer is a Windows program; a script plays its part.
  group('the installer', () {
    late Directory folder;
    setUp(() async => folder = await Directory.systemTemp.createTemp('update_test'));
    tearDown(() => folder.delete(recursive: true));

    Future<File> installer(String script) async {
      final file = File('${folder.path}/lgscobra-setup.exe');
      await file.writeAsString('#!/bin/sh\ncd "${folder.path}"\n$script\n');
      await Process.run('chmod', ['+x', file.path]);
      return file;
    }

    test('works unseen, and the app stays until everything is unpacked', () async {
      final file = await installer('echo "\$@" > asked\nsleep 0.3\ntouch done unpacked\nsleep 5');
      await File('${folder.path}/unpacked').create(); // Left behind by an earlier try.
      await UpdateService.unpack(file);
      expect(File('${folder.path}/done').existsSync(), isTrue);
      final asked = await File('${folder.path}/asked').readAsString();
      expect(asked.trim().split(' '), containsAll(['/VERYSILENT', '/SUPPRESSMSGBOXES', '/relaunch=yes']));
    });

    test('that gives up leaves the app open', () async {
      await expectLater(UpdateService.unpack(await installer('exit 7')), throwsA(isA<ProcessException>()));
    });
  }, skip: Platform.isWindows);

  group('the download', () {
    late Directory folder;
    setUp(() async => folder = await Directory.systemTemp.createTemp('update_test'));
    tearDown(() => folder.delete(recursive: true));

    Future<File> fetch(String expected, {int status = 200, List<double>? progress}) => UpdateService.fetch(
      AppUpdate(
        version: '2.28.0',
        currentVersion: '2.27.0',
        page: Uri.parse('https://github.com'),
        fileName: 'lgscobra-setup.exe',
        download: Uri.parse('https://github.com/setup'),
        sha256: expected,
      ),
      into: Directory('${folder.path}/updates'),
      onProgress: (value) => progress?.add(value),
      client: MockClient((_) async => http.Response.bytes(file, status)),
    );

    test('is kept when it is what was released', () async {
      final progress = <double>[];
      final saved = await fetch(digest, progress: progress);
      expect(await saved.readAsBytes(), file);
      expect(progress.last, 1);
    });

    test('is thrown away when it is not', () async {
      await expectLater(fetch('0' * 64), throwsA(isA<FileSystemException>()));
      expect(File('${folder.path}/updates/lgscobra-setup.exe').existsSync(), isFalse);
      await expectLater(fetch(digest, status: 503), throwsA(isA<HttpException>()));
    });
  });
}
