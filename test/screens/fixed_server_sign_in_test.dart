import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plezy/screens/settings/add_jellyfin_screen.dart';
import 'package:plezy/services/jellyfin_auth_service.dart';
import 'package:plezy/theme/mono_theme.dart';

import '../test_helpers/prefs.dart';

void main() {
  setUp(resetSharedPreferencesForTest);

  JellyfinConnectionAuthService service(List<http.Request> requests, {bool Function()? online}) =>
      JellyfinConnectionAuthService(
        clientName: 'test',
        clientVersion: 'test',
        deviceName: 'test',
        testHttpClientFactory: () => MockClient((request) async {
          requests.add(request);
          http.Response json(Object? body) =>
              http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});
          if (!(online?.call() ?? true)) throw Exception('offline');
          return switch (request.url.path) {
            '/streaming/System/Info/Public' => json({
              'Id': 'srv',
              'ServerName': 'hub',
              'Version': '10.11.11',
              'ProductName': 'Jellyfin Server',
            }),
            '/streaming/QuickConnect/Enabled' => json(false),
            _ => http.Response('', 401),
          };
        }),
      );

  Future<void> submit(WidgetTester tester, {String name = 'friend'}) async {
    await tester.enterText(find.byType(TextFormField).first, name);
    await tester.enterText(find.byType(TextFormField).last, 'secret');
    await tester.tap(find.text('Sign in'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump(const Duration(seconds: 1));
  }

  Widget app(List<http.Request> requests, {bool Function()? online}) => MaterialApp(
    theme: monoTheme(MonoPalette.cobra),
    home: Scaffold(
      body: AddJellyfinScreen(embedded: true, authServiceFactory: () => service(requests, online: online)),
    ),
  );

  testWidgets('asks only for credentials and sends them to the fixed server', (tester) async {
    final requests = <http.Request>[];
    await tester.pumpWidget(app(requests));
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsNWidgets(2));

    await submit(tester);

    final login = requests.singleWhere((r) => r.method == 'POST');
    expect(login.url.toString(), 'https://lgscobra.xyz/streaming/Users/AuthenticateByName');
    expect(jsonDecode(login.body), containsPair('Username', 'friend'));
    expect(requests.map((r) => r.url.host).toSet(), {'lgscobra.xyz'});
  });

  testWidgets('a space the phone keyboard added after the name does not matter', (tester) async {
    final requests = <http.Request>[];
    await tester.pumpWidget(app(requests));
    await tester.pumpAndSettle();
    await submit(tester, name: 'friend ');
    expect(jsonDecode(requests.singleWhere((r) => r.method == 'POST').body), containsPair('Username', 'friend'));
  });

  testWidgets('a server that was down at launch is retried on sign-in', (tester) async {
    final requests = <http.Request>[];
    var up = false;
    await tester.pumpWidget(app(requests, online: () => up));
    await tester.pumpAndSettle();
    expect(find.textContaining('offline'), findsNothing);

    up = true;
    await submit(tester);
    expect(requests.where((r) => r.method == 'POST'), hasLength(1));
  });
}
