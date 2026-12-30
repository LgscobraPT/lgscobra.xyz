import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plezy/trailers/trailer_view.dart';

import '../test_helpers/io_fakes.dart';

void main() {
  late Directory folder;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('trailer_view');
    PathProviderPlatform.instance = FakePathProvider(folder);
  });
  tearDown(() => folder.deleteSync(recursive: true));

  testWidgets('tells the browser its size, although the page is up before it', (tester) async {
    final told = <MethodCall>[];
    final messages = tester.binding.defaultBinaryMessenger;
    messages.setMockMethodCallHandler(
      const MethodChannel('io.jns.webview.win'),
      (call) async => switch (call.method) {
        'getWebViewVersion' => '1',
        'initialize' => {'textureId': 7},
        _ => null,
      },
    );
    messages.setMockMethodCallHandler(const MethodChannel('io.jns.webview.win/7'), (call) async {
      told.add(call);
      return null;
    });
    messages.setMockMethodCallHandler(const MethodChannel('io.jns.webview.win/7/events'), (_) async => null);

    final view = TrailerView.debugWindows();
    await tester.pumpWidget(
      Center(
        child: SizedBox(width: 400, height: 200, child: Builder(builder: view.build)),
      ),
    );
    expect(find.byType(Texture), findsNothing);

    await tester.runAsync(view.open);
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    expect(find.byType(Texture), findsOneWidget);
    expect(told.where((call) => call.method == 'setSize').map((call) => call.arguments), [
      [400.0, 200.0, tester.view.devicePixelRatio],
    ]);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(view.dispose);
  });
}
