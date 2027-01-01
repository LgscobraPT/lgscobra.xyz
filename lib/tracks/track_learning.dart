import 'dart:math' as math;

import '../media/media_source_info.dart';
import 'track_taste.dart';

/// What someone chose to hear and read in one title.
class TrackPick {
  const TrackPick({
    required this.traits,
    required this.at,
    this.name,
    this.audio,
    this.audioMeant = false,
    this.subtitle,
    this.subtitleMeant = false,
    this.heard,
    this.onlyHere = false,
  });

  final TitleTraits traits;

  /// Epoch milliseconds; the newer one wins a merge.
  final int at;

  /// The title's, to tell where something was learned.
  final String? name;

  final TrackTaste? audio;

  /// Whether they pressed it. Otherwise it was simply on, with others to
  /// choose from, when they changed the rest: a hint, no more.
  final bool audioMeant;

  /// [TrackTaste.off] for none.
  final TrackTaste? subtitle;
  final bool subtitleMeant;

  /// The language that was heard when [subtitle] was chosen.
  final String? heard;

  /// What they pressed themselves, of the two.
  TrackTaste? get meantAudio => audioMeant ? audio : null;
  TrackTaste? get meantSubtitle => subtitleMeant ? subtitle : null;

  /// Holds for this title alone: the next ones learn nothing from it.
  final bool onlyHere;

  TrackPick copyWith({int? at, bool? onlyHere}) => TrackPick(
    traits: traits,
    at: at ?? this.at,
    name: name,
    audio: audio,
    audioMeant: audioMeant,
    subtitle: subtitle,
    subtitleMeant: subtitleMeant,
    heard: heard,
    onlyHere: onlyHere ?? this.onlyHere,
  );

  Map<String, Object?> toJson() => {
    ...traits.toJson(),
    'at': at,
    'name': ?name,
    'audio': ?audio?.encode(),
    if (audioMeant) 'audioMeant': true,
    'subtitle': ?subtitle?.encode(),
    if (subtitleMeant) 'subtitleMeant': true,
    'heard': ?heard,
    if (onlyHere) 'onlyHere': true,
  };

  static TrackPick? fromJson(Object? json) {
    final traits = TitleTraits.fromJson(json);
    if (traits == null || json is! Map || json['at'] is! int) return null;
    return TrackPick(
      traits: traits,
      at: json['at'] as int,
      name: switch (json['name']) {
        final String name => name,
        _ => null,
      },
      audio: TrackTaste.decode(json['audio']),
      audioMeant: json['audioMeant'] == true,
      subtitle: TrackTaste.decode(json['subtitle']),
      subtitleMeant: json['subtitleMeant'] == true,
      heard: switch (json['heard']) {
        final String heard => heard,
        _ => null,
      },
      onlyHere: json['onlyHere'] == true,
    );
  }
}

/// What someone settled for a kind of title by hand.
class KindRule {
  const KindRule({required this.at, this.audio, this.subtitle, this.learnedSince = 0});

  final int at;

  /// Null leaves it to what is learned.
  final TrackTaste? audio;
  final TrackTaste? subtitle;

  /// What was chosen before this was asked to be forgotten.
  final int learnedSince;

  List<Object?> toJson() => [at, audio?.encode(), subtitle?.encode(), learnedSince];

  static KindRule? fromJson(Object? json) => switch (json) {
    [final int at, final Object? audio, final Object? subtitle, final int since, ...] => KindRule(
      at: at,
      audio: TrackTaste.decode(audio),
      subtitle: TrackTaste.decode(subtitle),
      learnedSince: since,
    ),
    _ => null,
  };
}

/// The rows of a source to start with; null leaves one to the server.
typedef TrackPlan = ({MediaAudioTrack? audio, MediaSubtitleTrack? subtitle, bool subtitlesOff});

extension TrackPlanOnSource on MediaSourceInfo {
  /// This source as if the server itself had chosen the rows of [plan].
  MediaSourceInfo startingWith(TrackPlan plan) {
    final (:audio, :subtitle, :subtitlesOff) = plan;
    return copyWith(
      audioTracks: audio == null ? null : [for (final row in audioTracks) row.withSelected(row.id == audio.id)],
      defaultAudioStreamIndex: audio == null ? null : audio.index ?? audio.id,
      subtitleTracks: subtitle == null && !subtitlesOff
          ? null
          : [for (final row in subtitleTracks) row.withSelected(row.id == subtitle?.id)],
      defaultSubtitleStreamIndex: subtitlesOff
          ? -1
          : subtitle == null
          ? null
          : subtitle.index ?? subtitle.id,
    );
  }
}

typedef _Vote = ({TrackTaste taste, double weight, TrackPick pick});

/// What the picks for one kind of title, and its rule, come down to.
class KindHabit {
  KindHabit(Iterable<TrackPick> picks, {this.rule}) {
    final counted = picks.where((pick) => !pick.onlyHere && pick.at >= (rule?.learnedSince ?? 0)).toList()
      ..sort((a, b) => b.at.compareTo(a.at));
    _audio = _votes(counted, (pick) => pick.audio, (pick) => pick.audioMeant);
    _subtitles = _votes(counted, (pick) => pick.subtitle, (pick) => pick.subtitleMeant);
  }

  final KindRule? rule;
  late final List<_Vote> _audio;
  late final List<_Vote> _subtitles;

  /// How much less each title counts than the one after it: two new choices
  /// in a row outweigh any number of old ones, one alone does not.
  static const _fading = 0.7;
  static const _hint = 0.4;

  /// One hint alone does not change what is heard.
  static const _enough = 0.6;

  static List<_Vote> _votes(
    List<TrackPick> picks,
    TrackTaste? Function(TrackPick pick) tasteOf,
    bool Function(TrackPick pick) meant,
  ) {
    final votes = <_Vote>[];
    for (final pick in picks) {
      final taste = tasteOf(pick);
      if (taste == null) continue;
      votes.add((taste: taste, weight: math.pow(_fading, votes.length) * (meant(pick) ? 1.0 : _hint), pick: pick));
    }
    return votes;
  }

  /// Most wanted first, each as it was last chosen.
  static List<({TrackTaste taste, double weight})> _ranked(Iterable<_Vote> votes) {
    final ranked = <({TrackTaste taste, double weight})>[];
    for (final vote in votes) {
      final at = ranked.indexWhere((other) => other.taste.isLike(vote.taste));
      if (at < 0) {
        ranked.add((taste: vote.taste, weight: vote.weight));
      } else {
        ranked[at] = (taste: ranked[at].taste, weight: ranked[at].weight + vote.weight);
      }
    }
    return ranked..sort((a, b) => b.weight.compareTo(a.weight));
  }

  /// Most wanted subtitles first. What was merely on in a single title says
  /// nothing yet.
  static List<TrackTaste> _wantedToRead(Iterable<_Vote> votes) => [
    for (final (:taste, weight: _) in _ranked(votes))
      if (votes.where((vote) => vote.taste.isLike(taste)) case final same
          when same.length > 1 || same.single.pick.subtitleMeant)
        taste,
  ];

  /// How much speaks for the language each title was made in.
  late final double _forOriginal = _audio
      .where((vote) => vote.taste.language == vote.pick.traits.original)
      .fold(0, (sum, vote) => sum + vote.weight);

  /// What is heard: a language, [TrackTaste.original], or null while nothing
  /// is known.
  late final TrackTaste? audio = rule?.audio ?? learnedAudio;

  /// What their choices alone come down to.
  TrackTaste? get learnedAudio {
    final best = _ranked(_audio).firstOrNull;
    if (best == null || best.weight < _enough) return null;
    // More than any one language explains: French films in French, Korean
    // ones in Korean.
    return _forOriginal > best.weight ? TrackTaste.original : best.taste;
  }

  /// What is read along with [audio].
  late final TrackTaste? subtitle = rule?.subtitle ?? learnedSubtitle;

  TrackTaste? get learnedSubtitle => _readWith(audio == null || audio!.isOriginal ? null : audio!.language).firstOrNull;

  bool get isEmpty => audio == null && subtitle == null;

  bool get isSettled => rule?.audio != null || rule?.subtitle != null;

  /// Whether a title like that of [pick] starts as was chosen there.
  bool startsLike(TrackPick pick) {
    bool same(TrackTaste? wanted, TrackTaste? now) =>
        wanted == null ||
        (now != null && (now.isOriginal ? wanted.language == pick.traits.original : now.isLike(wanted)));
    return same(pick.meantAudio, audio) && same(pick.meantSubtitle, subtitle);
  }

  /// Titles this was learned from, latest first.
  late final List<String> learnedFrom = {
    for (final pick in {
      for (final vote in _audio) vote.pick,
      for (final vote in _subtitles) vote.pick,
    }.toList()..sort((a, b) => b.at.compareTo(a.at)))
      ?pick.name,
  }.toList();

  /// What to read while [heard] is spoken, most wanted first.
  List<TrackTaste> _readWith(String? heard) {
    final same = heard == null ? _subtitles : _subtitles.where((vote) => vote.pick.heard == heard).toList();
    final ranked = _wantedToRead(same);
    // Without any, or without signs: then so be it.
    if (ranked.firstOrNull case final first? when first.isOff || first.isSigns) return [first];
    // Another language they read does better than none.
    return [
      ...ranked.where((taste) => !taste.isOff),
      for (final taste in _wantedToRead(_subtitles))
        if (!taste.isOff && !taste.isSigns && taste.language != heard && !ranked.any(taste.isLike)) taste,
    ];
  }

  /// What to start [source] with. What was chosen in the title itself, its
  /// [own], comes before the habit.
  TrackPlan planFor(MediaSourceInfo source, TitleTraits traits, {TrackPick? own}) {
    final audioRows = source.audioTracks;
    final chosenAudio = audioRows.where((row) => row.selected).firstOrNull;
    MediaAudioTrack? audioIn(TrackTaste? taste) => taste?.bestOf(audioRows, TrackTaste.ofAudioRow, chosen: chosenAudio);

    final audio = audioIn(own?.audio) ?? _habitualAudio(traits, audioIn);
    final playing = audio ?? chosenAudio ?? (audioRows.length == 1 ? audioRows.single : null);
    final heard = playing == null ? null : TrackTaste.ofAudioRow(playing)?.language;

    final chosenSubtitle = source.subtitleTracks.where((row) => row.selected).firstOrNull;
    for (final taste in _toRead(heard, own)) {
      if (taste.isOff) return (audio: audio, subtitle: null, subtitlesOff: true);
      MediaSubtitleTrack? rowFor(TrackTaste taste) =>
          taste.bestOf(source.subtitleTracks, TrackTaste.ofSubtitleRow, chosen: chosenSubtitle);
      // Signs in the language that is heard, where there is a choice.
      final signs = taste == TrackTaste.onlySigns && heard != null
          ? rowFor(TrackTaste(heard, use: TrackUse.signs))
          : null;
      final row = signs ?? rowFor(taste);
      if (row != null) return (audio: audio, subtitle: row, subtitlesOff: false);
      // No signs to read in this one.
      if (taste.isSigns) return (audio: audio, subtitle: null, subtitlesOff: true);
    }
    return (audio: audio, subtitle: null, subtitlesOff: false);
  }

  MediaAudioTrack? _habitualAudio(TitleTraits traits, MediaAudioTrack? Function(TrackTaste? taste) audioIn) {
    final audio = this.audio;
    final original = traits.original;
    if (audio == null) return null;
    if (audio.isOriginal) return original == null ? null : audioIn(TrackTaste(original));
    // Japanese because it is anime, or because it is the original? So far
    // both would explain it, and here they part: left alone until they say.
    if (rule?.audio == null &&
        original != null &&
        original != audio.language &&
        _forOriginal > 0 &&
        _forOriginal >= (_ranked(_audio).first.weight - 1e-9) &&
        audioIn(TrackTaste(original)) != null) {
      return null;
    }
    return audioIn(audio);
  }

  Iterable<TrackTaste> _toRead(String? heard, TrackPick? own) sync* {
    final mine = own?.subtitle;
    if (mine != null && (own!.subtitleMeant || own.heard == heard)) yield mine;
    final settled = rule?.subtitle;
    if (settled != null) {
      // Nobody needs to read what they already hear, unless that is how they
      // settled it.
      if (settled.isOff || settled.isSigns || settled.language != heard || audio?.language == heard) yield settled;
      return;
    }
    yield* _readWith(heard);
  }
}
