"""Writes down how long the app's own pictures take. For the check only."""
import re

with open('lib/pause_note.dart', 'w') as out:
    out.write(r"""import 'dart:io';

final List<String> _lines = [];

/// Kept in memory until it does not disturb.
void pauseNote(String line, {bool flush = false}) {
  _lines.add('${DateTime.now().toIso8601String()} $line');
  if (!flush && _lines.length < 400) return;
  try {
    File(r'C:\pause-log.txt').writeAsStringSync('${_lines.join('\n')}\n', mode: FileMode.append);
    _lines.clear();
  } catch (_) {}
}
""")


def change(path, *pairs):
    text = open(path, encoding='utf-8').read()
    for old, new in pairs:
        assert text.count(old) == 1, (path, old, text.count(old))
        text = text.replace(old, new)
    open(path, 'w', encoding='utf-8', newline='\n').write(text)


host = 'lib/widgets/video_controls/pause_screen/pause_screen_host.dart'
change(host,
       ("import '../../rasterized_gradient.dart';", "import '../../../pause_note.dart';\nimport '../../rasterized_gradient.dart';"),
       ("    _screen.addListener(_onScreenChanged);\n    widget.chrome.addListener(_onChromeChanged);",
        "    _screen.addListener(_onScreenChanged);\n    widget.chrome.addListener(_onChromeChanged);\n"
        "    WidgetsBinding.instance.addTimingsCallback((timings) {\n"
        "      for (final timing in timings) {\n"
        "        pauseNote('frame ${timing.timestampInMicroseconds(FramePhase.buildStart)} build ${timing.buildDuration.inMicroseconds} raster ${timing.rasterDuration.inMicroseconds}');\n"
        "      }\n    });"),
       ("import 'package:flutter/material.dart';", "import 'dart:ui' show FramePhase;\n\nimport 'package:flutter/material.dart';"),
       ("  void _onScreenChanged() {\n    if (!mounted) return;",
        "  void _onScreenChanged() {\n    if (!mounted) return;\n    pauseNote('screen coming=${_screen.isComing} open=${_screen.isOpen} cast=${_screen.castShown}', flush: true);"))
print('instrumented')
