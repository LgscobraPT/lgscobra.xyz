import 'dart:math' as math;

/// When one line of subtitles is on the screen, in seconds.
typedef SubtitleCue = ({double start, double end});

/// The spoken lines of a subtitle file, SRT, WebVTT or ASS, in order and never
/// two at once. Signs, songs and described sounds are left out: nobody says
/// them, or not when they are shown.
List<SubtitleCue> readSubtitleCues(String text) {
  final ass = text.contains(RegExp(r'^\s*\[(Events|Script Info)\]', multiLine: true, caseSensitive: false));
  final all = ass ? _readAss(text) : _readTimed(text);
  final spoken = [
    for (final line in all)
      if (line.spoken) line.cue,
  ];
  // Too few to be sure which are the spoken ones: whatever there is will do.
  return _apart(spoken.length >= 20 ? spoken : [for (final line in all) line.cue]);
}

typedef _Line = ({SubtitleCue cue, bool spoken});

final _times = RegExp(
  r'(?:(\d+):)?(\d{1,2}):(\d{1,2})[.,](\d{1,3})[ \t]*-->[ \t]*(?:(\d+):)?(\d{1,2}):(\d{1,2})[.,](\d{1,3})',
);
final _tags = RegExp(r'<[^>]*>|\{[^}]*\}');
final _unspoken = RegExp(r'^\s*(?:[\[(（【][^\])）】]*[\])）】]\s*|[♪♫#].*|\W*)$', dotAll: true);

List<_Line> _readTimed(String text) {
  final found = _times.allMatches(text).toList(growable: false);
  return [
    for (final (i, match) in found.indexed)
      (
        cue: (start: _seconds(match, 1), end: _seconds(match, 5)),
        spoken: !_unspoken.hasMatch(_wordsAfter(text, match.end, i + 1 < found.length ? found[i + 1].start : null)),
      ),
  ];
}

/// The text of a cue: from its times to the empty line after it.
String _wordsAfter(String text, int from, int? to) {
  final rest = text.substring(from, to);
  // What stands behind the times in WebVTT says where the line goes.
  final words = rest.indexOf('\n');
  if (words < 0) return '';
  final end = rest.indexOf(RegExp(r'\n[ \t\r]*\n'), words + 1);
  return rest.substring(words + 1, end < 0 ? null : end).replaceAll(_tags, '');
}

double _seconds(Match match, int group) {
  final fraction = match.group(group + 3)!;
  return int.parse(match.group(group) ?? '0') * 3600 +
      int.parse(match.group(group + 1)!) * 60 +
      int.parse(match.group(group + 2)!) +
      int.parse(fraction) / math.pow(10, fraction.length);
}

final _assTime = RegExp(r'^\s*(\d+):(\d{1,2}):(\d{1,2})[.:](\d{1,3})\s*$');
final _assPlaced = RegExp(r'\\(?:pos|move|org|clip|k|kf|ko|K|p[1-9])\b|\\[kK][fo]?\d');
final _assStyle = RegExp(
  r'(?:^|[^a-z])(?:signs?|songs?|ops?|eds?|lyrics?|karaoke|titles?|credits?|romaji|kanji|insert|opening|ending)(?:$|[^a-z])',
  caseSensitive: false,
);

List<_Line> _readAss(String text) {
  var start = 1, end = 2, style = 3, words = 9;
  final lines = <_Line>[];
  var events = false;
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (line.startsWith('[')) events = line.toLowerCase() == '[events]';
    if (!events) continue;
    if (line.startsWith('Format:')) {
      final names = [for (final name in line.substring(7).split(',')) name.trim().toLowerCase()];
      if (names.contains('start') && names.contains('end') && names.contains('text')) {
        start = names.indexOf('start');
        end = names.indexOf('end');
        style = names.indexOf('style');
        words = names.indexOf('text');
      }
    } else if (line.startsWith('Dialogue:')) {
      final parts = line.substring(9).split(',');
      if (parts.length <= words) continue;
      final from = _assTime.firstMatch(parts[start]), to = _assTime.firstMatch(parts[end]);
      if (from == null || to == null) continue;
      final said = parts.sublist(words).join(',');
      lines.add((
        cue: (start: _seconds(from, 1), end: _seconds(to, 1)),
        spoken:
            !_assPlaced.hasMatch(said) &&
            !(style >= 0 && _assStyle.hasMatch(parts[style].replaceAll(RegExp('[_-]'), ' '))) &&
            !_unspoken.hasMatch(said.replaceAll(_tags, '').replaceAll(RegExp(r'\\[Nnh]'), ' ')),
      ));
    }
  }
  return lines;
}

/// In order, with lines that overlap as one.
List<SubtitleCue> _apart(List<SubtitleCue> cues) {
  final sorted = [
    for (final cue in cues)
      if (cue.end > cue.start) cue,
  ]..sort((a, b) => a.start.compareTo(b.start));
  final apart = <SubtitleCue>[];
  for (final cue in sorted) {
    if (apart.isNotEmpty && cue.start < apart.last.end) {
      apart.last = (start: apart.last.start, end: math.max(apart.last.end, cue.end));
    } else {
      apart.add(cue);
    }
  }
  return apart;
}
