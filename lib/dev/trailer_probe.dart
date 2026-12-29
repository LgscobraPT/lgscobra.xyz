import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import '../trailers/trailer_source.dart';
import '../trailers/trailer_view.dart';

final _log = File(Platform.environment['PROBE_LOG'] ?? 'probe.log');
final _clock = Stopwatch()..start();
void say(String text) =>
    _log.writeAsStringSync('${_clock.elapsedMilliseconds} $text\n', mode: FileMode.append, flush: true);

void main() {
  FlutterError.onError = (d) => say('flutter error ${d.exceptionAsString()}');
  runZonedGuarded(() {
    WidgetsFlutterBinding.ensureInitialized();
    TrailerView.debugMessages = (m) => say('raw $m');
    runApp(const MaterialApp(home: Probe()));
  }, (e, s) => say('error $e'));
}

class Probe extends StatefulWidget {
  const Probe({super.key});
  @override
  State<Probe> createState() => _ProbeState();
}

class _ProbeState extends State<Probe> {
  TrailerView? view;

  @override
  void initState() {
    super.initState();
    unawaited(go());
  }

  Future<void> go() async {
    for (final (name, sources) in <(String, List<TrailerSource>)>[
      ('youtube', const [YouTubeTrailer('m8e-FF8MsqU')]),
      ('fallback', const [YouTubeTrailer('aqz-KE-bpKQ'), YouTubeTrailer('M7lc1UVf-VE')]),
      ('file', [FileTrailer(Platform.environment['PROBE_FILE'] ?? '')]),
    ]) {
      say('== $name');
      final v = TrailerView.create()!;
      final sub = v.events.listen((e) {
        say('$name ${e.name}');
        if (e == TrailerEvent.ready) unawaited(v.load(sources, muted: true));
      });
      try {
        await v.open();
        say('$name opened');
        setState(() => view = v);
        await Future<void>.delayed(const Duration(seconds: 14));
        await v.setSound(true);
        await v.pause();
        await v.play();
        await Future<void>.delayed(const Duration(seconds: 3));
        say('$name sound ok');
      } catch (e) {
        say('$name threw $e');
      }
      setState(() => view = null);
      await sub.cancel();
      await v.dispose();
      say('$name disposed');
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    say('done');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.red,
    body: view == null ? null : Builder(builder: view!.build),
  );
}
