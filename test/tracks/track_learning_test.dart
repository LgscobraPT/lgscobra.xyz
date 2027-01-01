import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/tracks/track_learning.dart';
import 'package:plezy/tracks/track_taste.dart';

const _ja = TrackTaste('ja');
const _en = TrackTaste('en');
const _pt = TrackTaste('pt');
const _fr = TrackTaste('fr');
const _ko = TrackTaste('ko');

const _anime = TitleTraits(TitleKind.anime, original: 'ja');

/// The first is the oldest.
KindHabit _habit(List<TrackPick> picks, {KindRule? rule}) =>
    KindHabit([for (final (i, pick) in picks.indexed) pick.copyWith(at: 100 + i)], rule: rule);

TrackPick _pick({
  TrackTaste? audio,
  TrackTaste? subtitle,
  String? heard,
  TitleTraits traits = _anime,
  bool audioMeant = true,
  bool subtitleMeant = true,
  bool onlyHere = false,
  String? name,
}) => TrackPick(
  traits: traits,
  at: 0,
  name: name,
  audio: audio,
  audioMeant: audio != null && audioMeant,
  subtitle: subtitle,
  subtitleMeant: subtitle != null && subtitleMeant,
  heard: heard ?? audio?.language,
  onlyHere: onlyHere,
);

/// A file with these, the first of each being the server's choice.
MediaSourceInfo _file(List<String> audio, [List<String> subtitles = const [], bool subtitlesOn = false]) =>
    MediaSourceInfo(
      videoUrl: 'x',
      chapters: const [],
      audioTracks: [
        for (final (i, code) in audio.indexed)
          MediaAudioTrack(id: i + 1, index: i + 1, languageCode: code, selected: i == 0),
      ],
      subtitleTracks: [
        for (final (i, code) in subtitles.indexed)
          MediaSubtitleTrack(
            id: i + 11,
            index: i + 11,
            languageCode: code.split('+').first,
            selected: subtitlesOn && i == 0,
            forced: code.endsWith('+signs'),
          ),
      ],
    );

/// What it starts with: "ja, pt", "ja, off", or "-" for what the server says.
String _start(KindHabit habit, MediaSourceInfo file, {TitleTraits traits = _anime, TrackPick? own}) {
  final plan = habit.planFor(file, traits, own: own);
  return '${plan.audio?.languageCode ?? '-'}, ${plan.subtitlesOff ? 'off' : plan.subtitle?.languageCode ?? '-'}';
}

void main() {
  group('the sound', () {
    test('one choice is enough to start the next one the same', () {
      final habit = _habit([_pick(audio: _ja, subtitle: _pt)]);
      expect(habit.audio, _ja);
      expect(habit.subtitle, _pt);
      expect(_start(habit, _file(['eng', 'jpn'], ['eng', 'por'])), 'jpn, por');
    });

    test('one other choice does not undo a habit, two in a row do', () {
      final old = [for (var i = 0; i < 20; i++) _pick(audio: _ja)];
      expect(_habit([...old, _pick(audio: _en)]).audio, _ja);
      expect(_habit([...old, _pick(audio: _en), _pick(audio: _en)]).audio, _en);
    });

    test('what was merely on is no more than a hint', () {
      expect(_habit([_pick(audio: _en, audioMeant: false, subtitle: _pt)]).audio, isNull);
      expect(_habit([for (var i = 0; i < 2; i++) _pick(audio: _en, audioMeant: false, subtitle: _pt)]).audio, _en);
    });

    test('what was kept to one title teaches nothing', () {
      expect(_habit([_pick(audio: _ja, onlyHere: true)]).isEmpty, isTrue);
    });

    test('films each in their own language are heard in the original one', () {
      const french = TitleTraits(TitleKind.movie, original: 'fr');
      const korean = TitleTraits(TitleKind.movie, original: 'ko');
      const english = TitleTraits(TitleKind.movie, original: 'en');
      final habit = _habit([_pick(audio: _fr, traits: french), _pick(audio: _ko, traits: korean)]);
      expect(habit.audio, TrackTaste.original);
      expect(_start(habit, _file(['por', 'eng']), traits: english), 'eng, -');
      expect(_start(habit, _file(['por', 'eng']), traits: const TitleTraits(TitleKind.movie)), '-, -');
    });

    test('left alone where the original and the usual language part for the first time', () {
      const american = TitleTraits(TitleKind.movie, original: 'en');
      const french = TitleTraits(TitleKind.movie, original: 'fr');
      final habit = _habit([_pick(audio: _en, traits: american)]);
      expect(_start(habit, _file(['fre', 'eng']), traits: french), '-, -');
      // Nothing to hesitate about: the original is not there.
      expect(_start(habit, _file(['por', 'eng']), traits: french), 'eng, -');
      final sure = _habit([_pick(audio: _en, traits: american), _pick(audio: _en, traits: french)]);
      expect(_start(sure, _file(['fre', 'eng']), traits: french), 'eng, -');
    });

    test('stays as it is where the language is missing', () {
      expect(_start(_habit([_pick(audio: _ja)]), _file(['eng', 'ger'])), '-, -');
    });
  });

  group('the subtitles', () {
    test('go with what is heard', () {
      final habit = _habit([
        _pick(audio: _ja, subtitle: _pt),
        _pick(audio: _ja, subtitle: _pt),
        _pick(audio: _pt, subtitle: TrackTaste.off),
      ]);
      expect(_start(habit, _file(['eng', 'jpn'], ['por'])), 'jpn, por');
      expect(_start(habit, _file(['por'], ['por'], true)), '-, off');
    });

    test('nobody is given the words they already hear', () {
      final habit = _habit([_pick(audio: _ja, subtitle: _en)]);
      expect(_start(habit, _file(['eng'], ['eng'])), '-, -');
    });

    test('without any stays without any', () {
      final habit = _habit([_pick(audio: _ja, subtitle: TrackTaste.off)]);
      expect(_start(habit, _file(['jpn'], ['por'], true)), 'jpn, off');
    });

    test('left off in a single title says nothing yet, in two it does', () {
      TrackPick leftOff() => _pick(audio: _ja, subtitle: TrackTaste.off, subtitleMeant: false);
      expect(_habit([leftOff()]).subtitle, isNull);
      expect(_start(_habit([leftOff()]), _file(['eng', 'jpn'], ['por'], true)), 'jpn, -');
      expect(_habit([leftOff(), leftOff()]).subtitle, TrackTaste.off);
    });

    test('the next best language is used where the first is missing', () {
      final habit = _habit([_pick(audio: _ja, subtitle: _en), _pick(audio: _ja, subtitle: _pt)]);
      expect(_start(habit, _file(['jpn'], ['eng'])), 'jpn, eng');
    });

    test('signs alone are no reason to show everything', () {
      final habit = _habit([
        _pick(
          audio: _en,
          subtitle: const TrackTaste('en', use: TrackUse.signs),
        ),
      ]);
      expect(_start(habit, _file(['jpn', 'eng'], ['eng'], true)), 'eng, off');
      final plan = habit.planFor(_file(['jpn', 'eng'], ['eng', 'eng+signs'], true), _anime);
      expect(plan.subtitle?.forced, isTrue);
    });
  });

  group('settled by hand', () {
    test('comes before what was learned', () {
      final habit = _habit([_pick(audio: _ja, subtitle: _pt)], rule: const KindRule(at: 1, audio: _en));
      expect(habit.audio, _en);
      expect(habit.learnedAudio, _ja);
      expect(habit.isSettled, isTrue);
    });

    test('subtitles for signs are taken in the language that is heard', () {
      final habit = _habit([], rule: const KindRule(at: 1, subtitle: TrackTaste.onlySigns));
      final plan = habit.planFor(_file(['por'], ['por', 'eng+signs', 'por+signs']), _anime);
      expect((plan.subtitle?.languageCode, plan.subtitle?.forced), ('por', true));
      expect(_start(habit, _file(['por'], ['por', 'eng+signs'])), '-, eng');
      expect(_start(habit, _file(['por'], ['por'], true)), '-, off');
    });

    test('subtitles are not shown in the language that is heard, unless both were settled', () {
      final file = _file(['por'], ['por']);
      expect(_start(_habit([], rule: const KindRule(at: 1, subtitle: _pt)), file), '-, -');
      expect(
        _start(
          _habit(
            [],
            rule: const KindRule(at: 1, audio: _pt, subtitle: _pt),
          ),
          file,
        ),
        'por, por',
      );
    });

    test('forgetting leaves out what was chosen before', () {
      final habit = KindHabit([
        _pick(audio: _ja).copyWith(at: 10),
        _pick(audio: _en).copyWith(at: 30),
      ], rule: const KindRule(at: 20, learnedSince: 20));
      expect(habit.audio, _en);
      expect(habit.isSettled, isFalse);
    });
  });

  test('what was chosen in the title itself comes first', () {
    final habit = _habit([for (var i = 0; i < 3; i++) _pick(audio: _ja, subtitle: _pt)]);
    final own = _pick(audio: _en, subtitle: TrackTaste.off, onlyHere: true);
    expect(_start(habit, _file(['jpn', 'eng'], ['por'], true), own: own), 'eng, off');
  });

  test('says where it was learned, latest first, once each', () {
    final habit = _habit([
      _pick(audio: _ja, name: 'A'),
      _pick(audio: _ja, name: 'B'),
      _pick(subtitle: _pt, heard: 'ja', name: 'C'),
      _pick(audio: _ja, name: 'D', onlyHere: true),
    ]);
    expect(habit.learnedFrom, ['C', 'B', 'A']);
  });

  test('a source starts as if the server had chosen it', () {
    final file = _file(['eng', 'jpn'], ['eng', 'por'], true);
    final started = file.startingWith((
      audio: file.audioTracks.last,
      subtitle: file.subtitleTracks.last,
      subtitlesOff: false,
    ));
    expect([for (final row in started.audioTracks) row.selected], [false, true]);
    expect([for (final row in started.subtitleTracks) row.selected], [false, true]);
    expect((started.defaultAudioStreamIndex, started.defaultSubtitleStreamIndex), (2, 12));

    final without = file.startingWith((audio: null, subtitle: null, subtitlesOff: true));
    expect([for (final row in without.audioTracks) row.selected], [true, false]);
    expect(without.subtitleTracks.any((row) => row.selected), isFalse);
    expect(without.defaultSubtitleStreamIndex, -1);
  });

  test('a choice and a rule survive being written down', () {
    final pick = _pick(audio: _ja, subtitle: _pt, name: 'A', onlyHere: true);
    expect(TrackPick.fromJson(pick.toJson())?.toJson(), pick.toJson());
    const rule = KindRule(at: 5, audio: _ja, learnedSince: 3);
    expect(KindRule.fromJson(rule.toJson())?.toJson(), rule.toJson());
    expect(TrackPick.fromJson({'kind': 'opera', 'at': 1}), isNull);
    expect(TrackPick.fromJson('x'), isNull);
    expect(KindRule.fromJson([1]), isNull);
  });
}
