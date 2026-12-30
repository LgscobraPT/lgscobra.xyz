import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/services/update_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/media_server_http_client.dart';
import 'package:plezy/utils/update_dialog.dart';

void main() {
  final update = AppUpdate(
    version: '2.28.0',
    currentVersion: '2.27.0',
    page: Uri.parse('https://github.com'),
    fileName: 'lgscobra-setup.exe',
    download: Uri.parse('https://github.com/setup'),
    sha256: '',
  );

  Future<void> open(WidgetTester tester, UpdateInstaller install) async {
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          theme: monoTheme(MonoPalette.dark),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showUpdateDialog(context, update, install: install),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets('asks first, and shows how far the download is', (tester) async {
    late void Function(double) report;
    final done = Completer<void>();
    await open(tester, (_, {required onProgress, abort}) {
      report = onProgress;
      return done.future;
    });
    expect(find.text(t.update.askTitle(version: '2.28.0')), findsOneWidget);
    expect(find.text(t.update.notes), findsOneWidget);

    await tester.tap(find.text(t.update.now));
    await tester.pump();
    report(0.43);
    await tester.pump();
    expect(find.text(t.update.downloading(percent: 43)), findsOneWidget);
    expect(find.text(t.update.now), findsNothing);

    report(1);
    await tester.pump();
    expect(find.text(t.update.installing), findsOneWidget);
    expect(find.text(t.common.cancel), findsNothing, reason: 'the installer cannot be stopped');

    done.complete();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('cancelling stops the download', (tester) async {
    AbortController? download;
    await open(tester, (_, {required onProgress, abort}) {
      download = abort;
      return Completer<void>().future;
    });
    await tester.tap(find.text(t.update.now));
    await tester.pump();
    await tester.tap(find.text(t.common.cancel));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(download!.isAborted, isTrue);
  });

  testWidgets('a failure points to GitHub, and Later closes', (tester) async {
    await open(tester, (_, {required onProgress, abort}) async => throw StateError('no installer'));
    await tester.tap(find.text(t.update.now));
    await tester.pumpAndSettle();
    expect(find.text(t.update.failed), findsOneWidget);
    expect(find.text(t.update.openPage), findsOneWidget);
    await tester.tap(find.text(t.common.later));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
  });
}
