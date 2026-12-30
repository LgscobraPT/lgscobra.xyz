import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import '../../media/finish_line.dart';
import '../../media/viewing_pace.dart';
import '../../mixins/disposable_change_notifier_mixin.dart';
import '../../profiles/series_paces.dart';
import '../../utils/app_logger.dart';

/// Works out the [FinishLine] of one series and keeps it right while the
/// series is watched and its pace changed.
class FinishLineController extends ChangeNotifier with DisposableChangeNotifierMixin {
  FinishLineController({required this.seriesId, required this._source, required this._paces}) {
    _paces.addListener(_work);
    unawaited(_paces.sync());
    unawaited(_load());
  }

  /// The server files what was just watched a moment after the player says so.
  static const _settle = Duration(milliseconds: 900);

  final String seriesId;
  final SeriesProgressSource _source;
  final SeriesPaces _paces;

  SeriesProgress? _progress;
  Future<ViewingHabit?>? _askingOthers;
  ViewingHabit? _others;
  FinishLine? _line;
  Timer? _reload;
  int _turn = 0;

  /// Null until it is known, and where there is nothing to say.
  FinishLine? get line => _line;

  void choose(ViewingPace? pace) => _paces.choose(seriesId, pace);

  /// Reads the series again, once several changes in a row are over.
  void refresh() {
    _reload?.cancel();
    _reload = Timer(_settle, () => unawaited(_load()));
  }

  Future<void> _load() async {
    final turn = ++_turn;
    try {
      final progress = await _source.fetchSeriesProgress(seriesId);
      if (ViewingHabit.of(progress.watchedAt) == null) _others = await (_askingOthers ??= _askOthers());
      if (isDisposed || turn != _turn) return;
      _progress = progress;
      _work();
    } catch (error, stackTrace) {
      appLogger.w('No finish line for this series', error: error, stackTrace: stackTrace);
    }
  }

  /// How they watch series in general, for one they have not got a pace in.
  Future<ViewingHabit?> _askOthers() async {
    try {
      final times = await _source.fetchEpisodeTimes();
      return ViewingHabit.across([
        for (final MapEntry(:key, :value) in times.entries)
          if (key != seriesId) withoutMarkedTogether(value),
      ]);
    } catch (error, stackTrace) {
      appLogger.d('No pace of other series', error: error, stackTrace: stackTrace);
      return null;
    }
  }

  void _work() {
    final progress = _progress;
    if (progress == null) return;
    _line = progress.episodes.isEmpty
        ? null
        : FinishLine.of(progress, now: clock.now(), pace: _paces[seriesId], otherSeries: _others);
    safeNotifyListeners();
  }

  @override
  void dispose() {
    _reload?.cancel();
    _paces.removeListener(_work);
    super.dispose();
  }
}
