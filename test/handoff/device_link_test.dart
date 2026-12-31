import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/handoff/device_link.dart';
import 'package:plezy/services/jellyfin_client.dart';

import '../test_helpers/backend_client_fixtures.dart';

Map<String, dynamic> _session(
  String id, {
  String user = 'user-1',
  String? device,
  String app = 'lgscobra.xyz Android',
}) => {'Id': id, 'UserId': user, 'DeviceId': device ?? 'device-$id', 'Client': app};

void main() {
  late List<(String path, Map<String, dynamic> body)> sent;
  late List<Map<String, dynamic>> sessions;

  JellyfinClient client({String baseUrl = 'https://jf.example.com', String userId = 'user-1'}) =>
      JellyfinClient.forTesting(
        connection: testJellyfinConnection(baseUrl: baseUrl, userId: userId),
        httpClient: MockClient((request) async {
          if (request.method == 'POST') {
            sent.add((request.url.path, jsonDecode(request.body) as Map<String, dynamic>));
            return http.Response('', 204);
          }
          return http.Response(jsonEncode(sessions), 200, headers: const {'content-type': 'application/json'});
        }),
      );

  setUp(() {
    sent = [];
    sessions = [
      _session('own', device: 'device-1'),
      _session('phone'),
      _session('tv'),
      // Another app would try to obey, and another account is not ours to tell.
      _session('web', app: 'Jellyfin Web'),
      _session('friend', user: 'user-2'),
    ];
  });

  test('a note goes to the other devices of the account that have this app open', () async {
    expect(await client().otherDevices(), {'device-phone', 'device-tv'});
    expect(await client().tellDevices({'what': 'at'}), 2);
    expect(sent.map((request) => request.$1), ['/Sessions/phone/Command', '/Sessions/tv/Command']);
    expect(sent.first.$2, {
      'Name': 'SendString',
      'Arguments': {'lgscobra': '{"what":"at"}'},
    });
  });

  test('a note for one device goes to that one', () async {
    expect(await client().tellDevices({'what': 'take'}, only: 'device-tv'), 1);
    expect(sent.single.$1, '/Sessions/tv/Command');
    expect(await client().tellDevices({'what': 'take'}, only: 'device-gone'), 0);
    expect(sent, hasLength(1));
  });

  test('the server writes the id of the account in its own way', () async {
    sessions = [_session('phone', user: 'A1B2C3D4-0000-0000-0000-000000000001')];
    expect(await client(userId: 'a1b2c3d4000000000000000000000001').otherDevices(), {'device-phone'});
  });

  test('hears notes from its own account only', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final connected = Completer<WebSocket>();
    server.listen((request) async => connected.complete(await WebSocketTransformer.upgrade(request)));

    final channel = client(baseUrl: 'http://127.0.0.1:${server.port}').createLibraryEventChannel()!;
    addTearDown(channel.dispose);
    final heard = <Map<String, dynamic>>[];
    final listening = DeviceNotes().stream.listen(heard.add);
    addTearDown(listening.cancel);
    channel.start();
    final socket = await connected.future;
    addTearDown(socket.close);

    void command(String sender, Object? note, {String name = 'SendString', String argument = 'lgscobra'}) => socket.add(
      jsonEncode({
        'MessageType': 'GeneralCommand',
        'Data': {
          'Name': name,
          'ControllingUserId': sender,
          'Arguments': {argument: note},
        },
      }),
    );
    command('user-2', '{"n":1}');
    command('user-1', '{"n":2}', argument: 'String');
    command('user-1', '{"n":3}', name: 'DisplayMessage');
    command('user-1', 'no json');
    command('user-1', '[4]');
    command('user-1', null);
    command('user-1', '{"n":5}');
    await DeviceNotes().stream.firstWhere((note) => note['n'] == 5).timeout(const Duration(seconds: 5));
    expect(heard, [
      {'n': 5},
    ]);
  });
}
