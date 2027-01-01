import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';

import '../media/media_item.dart';
import '../media/media_source_info.dart';
import '../mpv/mpv.dart';
import '../services/player_sync_offsets.dart';
import '../utils/app_logger.dart';
import '../utils/codec_utils.dart';
import '../utils/media_server_http_client.dart';
import 'subtitle_cues.dart';
import 'subtitle_fit.dart';
import 'subtitle_fit_store.dart';
import 'subtitle_matcher.dart';
import 'subtitle_sync_glimpse.dart';
import 'voice_sound.dart';
import 'voice_source.dart';
import 'voice_stretch.dart';

/// What is being watched, as far as its subtitles are concerned.
@immutable
class SubtitleSyncSubject {
  const SubtitleSyncSubject({
    required this.item,
    required this.sourceId,
    required this.track,
    required this.source,
    required this.length,
  });

  final MediaItem item;
  final String? sourceId;

  /// The subtitles on show. Null when there are none, or nobody knows which.
  final MediaSubtitleTrack? track;

  /// Null without a connection to the server.
  final VoiceSource? source;
  final Duration length;

  /// Stands for the subtitles of one file. What they are is part of it, for the
  /// numbers move when a file is added.
  String? get key => switch (track) {
    null => null,
    final track =>
      '${item.serverId}:${item.id}:${sourceId ?? ''}:${track.id}:${track.codec ?? ''}:${track.languageCode ?? ''}',
  };
}

enum SubtitleSyncObstacle {
  /// Pictures instead of text: there is nothing to read the times from.
  pictures,

  /// A downloaded film without the server.
  offline,
}

enum SubtitleSyncPhase { idle, working, done, failed }

/// Lines the subtitles up with the voices, and remembers it.
///
/// It listens to three short pieces of the film first, which is enough for most
/// films and takes a few seconds. If that leaves doubts it listens on. Once the
/// subtitles are in place it goes through the rest unhurried, in case they
/// belong to a version with other scenes and go off again later.
class SubtitleSync extends ChangeNotifier {
  SubtitleSync({required this._player, required this._subject, this.onEnded});

  /// Null before the first film and after the last one.
  final Player? Function() _player;
  final SubtitleSyncSubject? Function() _subject;

  /// Told when [start] is [SubtitleSyncPhase.done] or has failed while nobody
  /// looks at it, see [watchers].
  final VoidCallback? onEnded;

  /// How many places on the screen show how it goes.
  int watchers = 0;

  /// A pause between the pieces of the unhurried part, so that the film always
  /// comes first.
  @visibleForTesting
  static Duration breather = const Duration(seconds: 3);

  SubtitleSyncPhase get phase => _phase;
  SubtitleSyncPhase _phase = SubtitleSyncPhase.idle;

  /// How far along it is, from 0 to 1.
  double get progress => _progress;
  double _progress = 0;

  /// How far the lines moved, later when above zero, while [phase] is done.
  Duration get moved => _moved;
  Duration _moved = Duration.zero;

  /// A piece of the film to show what was done, while [phase] is done.
  SubtitleSyncGlimpse? get glimpse => _glimpse;
  SubtitleSyncGlimpse? _glimpse;

  ({String key, SubtitleFit? fit})? _before;
  String? _key;
  AbortController? _job;
  bool _disposed = false;

  /// What was lined up since the player opened, saved or not.
  final _fits = <String, SubtitleFit>{};

  /// Whether the subtitles on show could be lined up.
  bool get isOffered => _subject()?.track != null;

  SubtitleSyncObstacle? get obstacle {
    final subject = _subject();
    if (subject?.source == null) return SubtitleSyncObstacle.offline;
    if (!CodecUtils.isTextSubtitleCodec(subject?.track?.codec)) return SubtitleSyncObstacle.pictures;
    return null;
  }

  /// Whether the subtitles on show were lined up, now or some other day.
  bool get isLinedUp => switch (_remembered(_subject())) {
    null => false,
    // Put back to nothing by hand.
    final fit => fit != SubtitleFit.shift(0),
  };

  /// For [PlayerSyncOffsets.subtitleFitFor].
  SubtitleFit? fitFor(MediaItem item) {
    final subject = _subject();
    return subject?.item.id == item.id ? _remembered(subject) : null;
  }

  SubtitleFit? _remembered(SubtitleSyncSubject? subject) {
    final key = subject?.key;
    return key == null ? null : _fits[key] ?? SubtitleFitStore.read(key);
  }

  /// To be called whenever the film or its subtitles may have changed.
  void showingChanged() {
    final subject = _subject(), player = _player();
    final key = subject?.key;
    if (key == _key || subject == null || player == null) return;
    _key = key;
    _stop();
    _before = null;
    _set(SubtitleSyncPhase.idle);
    unawaited(_apply(player, subject));
  }

  Future<void> _apply(Player player, SubtitleSyncSubject subject) async {
    try {
      await PlayerSyncOffsets.of(player).applySubtitlesFor(subject.item);
    } catch (error) {
      appLogger.w('Could not move the subtitles (${error.runtimeType})');
    }
  }

  /// The one press.
  Future<void> start() async {
    final subject = _subject(), player = _player();
    final key = subject?.key;
    if (subject == null || player == null || key == null) return;
    if (obstacle != null || _phase == SubtitleSyncPhase.working) return;
    _stop();
    _key = key;
    final offsets = PlayerSyncOffsets.of(player);
    final job = _job = AbortController();
    bool isCurrent() => !_disposed && identical(_job, job) && !job.isAborted;
    _before = (key: key, fit: _remembered(subject));
    final delayBefore = offsets.subtitleMs;
    _progress = 0;
    _set(SubtitleSyncPhase.working);
    final watch = Stopwatch()..start();
    try {
      final text = await subject.source!.subtitleText(
        subject.item.id,
        subject.track!,
        sourceId: subject.sourceId,
        abort: job,
      );
      final cues = await compute(readSubtitleCues, text);
      if (!isCurrent()) return;
      _advance(0.15);

      final length = _lengthOf(subject, cues);
      final ear = _Ear(subject, job, cues);
      final first = chooseStretches(cues, length: length, count: 3, near: player.state.position.inMilliseconds / 1000);
      await Future.wait([
        for (final part in first) ear.listen(part).then((_) => isCurrent() ? _advance(_progress + 0.15) : null),
      ]);
      var match = await ear.match();
      if (match == null || !match.isSure) {
        // Not sure yet: on to the rest, two at a time, checking on the way.
        final rest = ear.rest(length).slices(2).toList(growable: false);
        for (final (i, parts) in rest.indexed) {
          if (!isCurrent()) return;
          await Future.wait(parts.map(ear.listen));
          _advance(0.6 + 0.4 * (i + 1) / rest.length);
          match = await ear.match();
          if (match != null && match.isSure) break;
        }
      }
      if (!isCurrent()) return;
      appLogger.i(
        'Subtitles against voices: ${match?.fit}, sureness ${match?.sureness.toStringAsFixed(1)}, '
        '${match?.lines} lines, ${ear.heard.length} pieces, ${watch.elapsedMilliseconds} ms',
      );
      if (match == null || !match.isSure) {
        _job = null;
        _end(SubtitleSyncPhase.failed);
        return;
      }
      await _use(player, subject, key, match.fit);
      if (!isCurrent()) return;
      _moved = Duration(milliseconds: offsets.subtitleMs - delayBefore);
      _glimpse = _glimpseOf(cues, ear, match.fit, first.first.start, delayBefore / 1000);
      _end(SubtitleSyncPhase.done);
      await _checkTheRest(player, subject, key, ear, length, isCurrent);
    } catch (error) {
      if (!isCurrent()) return;
      // The type only: a message can hold the address, and with it the token.
      appLogger.w('Could not line up the subtitles (${error.runtimeType})');
      if (_phase == SubtitleSyncPhase.working) _end(SubtitleSyncPhase.failed);
    } finally {
      if (identical(_job, job)) _job = null;
    }
  }

  /// Of the part nearest to where the film is, if that was heard.
  static SubtitleSyncGlimpse? _glimpseOf(
    List<SubtitleCue> cues,
    _Ear ear,
    SubtitleFit fit,
    double start,
    double delayBefore,
  ) {
    final near = minBy(ear.heard, (stretch) => (stretch.start - start).abs())!;
    return SubtitleSyncGlimpse.of(cues, near, fit, moved: fit.delayAt(near.start + near.seconds / 2) - delayBefore);
  }

  Future<void> _checkTheRest(
    Player player,
    SubtitleSyncSubject subject,
    String key,
    _Ear ear,
    double length,
    bool Function() isCurrent,
  ) async {
    Future<bool> listen(List<Part> parts) async {
      for (final part in parts) {
        await Future<void>.delayed(breather);
        // A film that waits for its own data has nothing to spare.
        while (isCurrent() && player.state.buffering) {
          await Future<void>.delayed(breather);
        }
        if (!isCurrent()) return false;
        await ear.listen(part);
      }
      return isCurrent();
    }

    if (!await listen(ear.rest(length))) return;
    var match = await ear.match();
    // Where the delay changes in a part that was skipped, that part tells where
    // exactly.
    for (var round = 0; round < 2 && match != null && !match.fit.isSteady; round++) {
      final around = [
        for (final piece in match.fit.pieces.skip(1))
          ...unheardParts(ear.heard, from: math.max(piece.from - 240, 0), to: math.min(piece.from + 240, length)),
      ];
      if (around.isEmpty) break;
      if (!await listen(around)) return;
      match = await ear.match();
    }
    if (!isCurrent() || match == null || !match.isSure) return;
    appLogger.i('Subtitles against the whole film: ${match.fit}, sureness ${match.sureness.toStringAsFixed(1)}');
    await _use(player, subject, key, match.fit);
  }

  Future<void> _use(Player player, SubtitleSyncSubject subject, String key, SubtitleFit fit) async {
    _fits[key] = fit;
    await PlayerSyncOffsets.of(player).applySubtitlesFor(subject.item);
    await SubtitleFitStore.write(key, fit);
  }

  /// Back to how it was before [start].
  Future<void> undo() async {
    final before = _before, subject = _subject(), player = _player();
    _stop();
    _before = null;
    _set(SubtitleSyncPhase.idle);
    if (before == null || subject == null || player == null || subject.key != before.key) return;
    if (before.fit case final fit?) return _use(player, subject, before.key, fit);
    _fits.remove(before.key);
    await SubtitleFitStore.forget(before.key);
    await _apply(player, subject);
  }

  void cancel() {
    if (_phase != SubtitleSyncPhase.working) return;
    _stop();
    _set(SubtitleSyncPhase.idle);
  }

  /// Takes over a delay the viewer set by hand, for subtitles that were lined
  /// up. False when they were not: then it is a delay like any other.
  Future<bool> setByHand(int delayMs) async {
    final subject = _subject(), player = _player();
    final fit = _remembered(subject), key = subject?.key;
    if (subject == null || player == null || fit == null || key == null) return false;
    _stop();
    _before = null;
    _set(SubtitleSyncPhase.idle);
    final now = fit.delayAt(player.state.position.inMilliseconds / 1000);
    await _use(player, subject, key, delayMs == 0 ? SubtitleFit.shift(0) : fit.later(delayMs / 1000 - now));
    return true;
  }

  double _lengthOf(SubtitleSyncSubject subject, List<SubtitleCue> cues) {
    if (subject.length > Duration.zero) return subject.length.inMilliseconds / 1000;
    return cues.isEmpty ? 0 : cues.last.end;
  }

  void _advance(double progress) {
    if (_phase != SubtitleSyncPhase.working) return;
    _progress = progress.clamp(0, 1);
    _tell();
  }

  void _set(SubtitleSyncPhase phase) {
    if (_phase == phase && phase != SubtitleSyncPhase.working) return;
    _phase = phase;
    _tell();
  }

  void _end(SubtitleSyncPhase phase) {
    _set(phase);
    if (watchers == 0) onEnded?.call();
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  void _stop() {
    _job?.abort();
    _job = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _stop();
    super.dispose();
  }
}

/// What was heard of one film so far.
class _Ear {
  _Ear(this._subject, this._job, this._cues);

  final SubtitleSyncSubject _subject;
  final AbortController _job;
  final List<SubtitleCue> _cues;
  final List<VoiceStretch> heard = [];

  Future<void> listen(Part part) async {
    final bytes = await _subject.source!.voices(
      _subject.item.id,
      start: part.start,
      seconds: part.seconds,
      sourceId: _subject.sourceId,
      abort: _job,
    );
    final stretch = await _stretchOf(bytes, part.start);
    if (stretch != null) heard.add(stretch);
  }

  // Apart from [listen], so that only these two travel to the other isolate.
  static Future<VoiceStretch?> _stretchOf(Uint8List bytes, double start) => Isolate.run(() {
    final sound = readVoiceSound(bytes);
    return sound == null ? null : VoiceStretch.listen(sound, start: start);
  });

  Future<SubtitleMatch?> match() => _matchOf(_cues, heard);

  static Future<SubtitleMatch?> _matchOf(List<SubtitleCue> cues, List<VoiceStretch> heard) =>
      Isolate.run(() => matchSubtitles(cues, heard));

  /// An episode is worth listening to from one end to the other. A long film
  /// gets a piece every six minutes.
  List<Part> rest(double length) {
    if (length < 50 * 60) return unheardParts(heard, from: 0, to: length);
    return [
      for (final part in chooseStretches(_cues, length: length, count: (length / 360).round()))
        if (!heard.any((stretch) => part.start < stretch.end && part.start + part.seconds > stretch.start)) part,
    ];
  }
}
