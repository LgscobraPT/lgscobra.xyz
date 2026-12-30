import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/app_config.dart';
import 'package:plezy/profiles/viewer_history.dart';
import 'package:plezy/services/base_shared_preferences_service.dart';
import 'package:plezy/services/jellyfin_client.dart';

import '../test_helpers/backend_client_fixtures.dart';
import '../test_helpers/prefs.dart';

void main() {
  late List<(String, Uri, Object?)> requests;
  late JellyfinClient client;
  late bool hasAddOn;
  late List<Object> lists;

  setUp(() async {
    resetSharedPreferencesForTest();
    ViewerHistory.debugReset();
    ViewerHistory.attach(await BaseSharedPreferencesService.sharedCache());
    requests = [];
    hasAddOn = true;
    lists = [
      {'Name': 'Someone else', 'Url': 'https://lists.test/manifest.json', 'Enabled': true},
    ];
    client = JellyfinClient.forTesting(
      connection: testJellyfinConnection(),
      httpClient: MockClient((request) async {
        final body = request.body.isEmpty ? null : jsonDecode(request.body);
        requests.add((request.method, request.url, body));
        final path = request.url.path;
        if (path.startsWith('/Lgscobra') && !hasAddOn) return http.Response('', 404);
        final Object answer = switch (path) {
          '/Lgscobra/People' => {
            'People': [
              {'Id': 'a', 'Name': 'Alex', 'Me': true},
              {'Name': 'nobody'},
            ],
          },
          '/Lgscobra/People/a.viewer-1' => {
            'Person': {'Id': 'a.viewer-1', 'Name': 'Kid', 'Account': 'Alex'},
          },
          '/Repositories' when request.method == 'GET' => lists,
          _ => <String, Object>{},
        };
        return http.Response(jsonEncode(answer), 200, headers: const {'content-type': 'application/json'});
      }),
    );
    addTearDown(client.close);
  });
  tearDown(ViewerHistory.debugReset);

  Iterable<(String, Uri, Object?)> to(String path) => requests.where((request) => request.$2.path == path);

  test('asks for everyone as the open profile', () async {
    expect((await client.fetchPeople())!.single.name, 'Alex');
    expect(to('/Lgscobra/People').single.$2.queryParameters['profile'], 'main');
    ViewerHistory.select('viewer-1');
    await client.fetchPeople();
    expect(to('/Lgscobra/People').last.$2.queryParameters['profile'], 'viewer-1');
    expect((await client.fetchPersonProfile('a.viewer-1'))!.person.account, 'Alex');
  });

  test('a server without the add-on has no people', () async {
    hasAddOn = false;
    expect(await client.fetchPeople(), isNull);
    expect(await client.fetchPersonProfile('a'), isNull);
  });

  Future<void> watch() async {
    const hour = Duration(hours: 1);
    await client.reportPlaybackStarted(itemId: 'e1', position: Duration.zero, duration: hour);
    await client.reportPlaybackProgress(itemId: 'e1', position: const Duration(seconds: 10), duration: hour);
    await client.reportPlaybackProgress(
      itemId: 'e1',
      position: const Duration(seconds: 11),
      duration: hour,
      isPaused: true,
    );
    await client.reportPlaybackStopped(itemId: 'e1', position: const Duration(seconds: 12), duration: hour);
    await Future<void>.delayed(Duration.zero);
  }

  test('says what an extra profile plays, and that it stopped', () async {
    ViewerHistory.select('viewer-1');
    await watch();
    final told = [for (final (_, _, body) in to('/Lgscobra/Here')) body as Map<String, dynamic>];
    expect([for (final body in told) body['Profile']], everyElement('viewer-1'));
    expect([for (final body in told) (body['ItemId'], body['Paused'])], [('e1', false), ('e1', true), (null, false)]);
  });

  test('has nothing to say for the account itself, or without the add-on', () async {
    await watch();
    expect(to('/Lgscobra/Here'), isEmpty, reason: 'the server knows');
    hasAddOn = false;
    await client.fetchPeople();
    ViewerHistory.select('viewer-1');
    await watch();
    expect(to('/Lgscobra/Here'), isEmpty);
  });

  test('installs the add-on next to the lists that are there, then restarts', () async {
    await client.installPeopleAddOn();
    final saved = requests.firstWhere((request) => request.$1 == 'POST' && request.$2.path == '/Repositories');
    expect(
      [for (final list in saved.$3! as List) (list as Map)['Url']],
      ['https://lists.test/manifest.json', peopleAddOnListUrl],
    );
    final install = requests.firstWhere((request) => request.$2.path.startsWith('/Packages/Installed/'));
    expect(install.$2.queryParameters['repositoryUrl'], peopleAddOnListUrl);
    expect(requests.last.$2.path, '/System/Restart');

    lists.add({'Name': 'lgscobra.xyz', 'Url': peopleAddOnListUrl, 'Enabled': true});
    requests.clear();
    await client.installPeopleAddOn();
    expect(requests.where((request) => request.$1 == 'POST' && request.$2.path == '/Repositories'), isEmpty);
  });
}
