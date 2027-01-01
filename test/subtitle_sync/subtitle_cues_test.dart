import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/subtitle_sync/subtitle_cues.dart';

void main() {
  /// Enough lines for the unspoken ones to be left out.
  String many(String Function(int n) line) => [for (var n = 0; n < 20; n++) line(n)].join('\n');

  String srtLine(int n, String words) =>
      '$n\n00:01:${'$n'.padLeft(2, '0')},100 --> 00:01:${'$n'.padLeft(2, '0')},900\n$words\n';

  test('reads SRT, also with Windows line ends and hours', () {
    final cues = readSubtitleCues(
      '\uFEFF1\r\n01:02:03,500 --> 01:02:05,250\r\nHello\r\nthere\r\n\r\n2\r\n01:02:06,000 --> 01:02:07,000\r\nBye\r\n',
    );
    expect(cues, [(start: 3723.5, end: 3725.25), (start: 3726.0, end: 3727.0)]);
  });

  test('reads WebVTT without hours and with settings behind the times', () {
    final cues = readSubtitleCues('WEBVTT\n\nintro\n00:03.5 --> 00:05.000 line:90% align:center\n<v Ann>Hello</v>\n');
    expect(cues, [(start: 3.5, end: 5.0)]);
  });

  test('leaves out sounds and songs', () {
    final text = many((n) => srtLine(n, 'Word $n'));
    for (final unspoken in ['[door creaks]', '(SIGHS)', '♪ La la la ♪', '<i>[music]</i>', '...']) {
      expect(readSubtitleCues('$text\n${srtLine(40, unspoken)}'), hasLength(20), reason: unspoken);
    }
    expect(readSubtitleCues('$text\n${srtLine(40, '[softly] Come here')}'), hasLength(21));
  });

  test('keeps whatever there is when there is little', () {
    expect(readSubtitleCues(srtLine(1, '[door creaks]')), hasLength(1));
  });

  test('reads ASS, without its signs, songs and placed text', () {
    String line(int n, String style, String words) =>
        'Dialogue: 0,0:00:${'$n'.padLeft(2, '0')}.10,0:00:${'$n'.padLeft(2, '0')}.90,$style,,0,0,0,,$words';
    final text =
        '[Script Info]\nTitle: x\n[V4+ Styles]\nFormat: Name, Fontname\nStyle: Default,Arial\n[Events]\n'
        'Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n'
        '${many((n) => line(n, 'Default', 'Well, {\\i1}yes{\\i0}, $n'))}\n'
        '${line(41, 'Signs', 'Station')}\n'
        '${line(42, 'OP_Romaji', 'la la')}\n'
        '${line(43, 'Default', '{\\pos(10,20)}Station')}\n'
        'Comment: 0,0:00:44.00,0:00:45.00,Default,,0,0,0,,note\n';
    final cues = readSubtitleCues(text);
    expect(cues, hasLength(20));
    expect(cues[3], (start: 3.1, end: 3.9));
  });

  test('puts lines in order and joins those at the same time', () {
    final cues = readSubtitleCues(
      '1\n00:00:09,000 --> 00:00:10,000\nC\n\n2\n00:00:01,000 --> 00:00:03,000\nA\n\n3\n00:00:02,000 --> 00:00:04,000\nB\n',
    );
    expect(cues, [(start: 1.0, end: 4.0), (start: 9.0, end: 10.0)]);
  });

  test('finds nothing in something else', () {
    expect(readSubtitleCues(''), isEmpty);
    expect(readSubtitleCues('<html><body>Not found</body></html>'), isEmpty);
  });
}
