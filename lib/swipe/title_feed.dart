import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../media/media_item.dart';
import '../media/time_pick.dart';
import '../media/title_copies.dart';
import '../utils/app_logger.dart';

/// Every title of [libraries] once, in the order to come across them.
///
/// By chance, better rated ones a little sooner, and the libraries mixed. What
/// one has not seen comes first, then what [shown] had a turn before, and last
/// what was watched. A title one is in the middle of is no discovery.
List<TimedTitle> swipeOrder(List<List<TimedTitle>> libraries, {Set<String> shown = const {}, math.Random? random}) {
  final chance = random ?? math.Random();
  final names = <(String, int?)>{};
  final piles = <List<TimedTitle>>[];
  for (final library in libraries) {
    final draw = {
      for (final title in library)
        // The same film can be in two libraries.
        if (!title.started && names.add((foldTitle(title.name), title.year)))
          title: math.pow(chance.nextDouble(), 1 / (0.4 + (title.rating ?? 6) / 10)).toDouble(),
    };
    int turn(TimedTitle title) => title.watched
        ? 2
        : shown.contains(title.id)
        ? 1
        : 0;
    piles.add(
      draw.keys.toList()..sort((a, b) {
        final byTurn = turn(a).compareTo(turn(b));
        return byTurn != 0 ? byTurn : draw[b]!.compareTo(draw[a]!);
      }),
    );
  }
  // A library of ten thousand films should not drown one of forty series.
  final shares = [for (final pile in piles) math.sqrt(pile.length)];
  final drawn = List.filled(piles.length, 0);
  final order = <TimedTitle>[];
  while (true) {
    int? from;
    double? least;
    for (final (i, pile) in piles.indexed) {
      if (drawn[i] >= pile.length) continue;
      final due = (drawn[i] + chance.nextDouble()) / shares[i];
      if (least == null || due < least) (from, least) = (i, due);
    }
    if (from == null) return order;
    order.add(piles[from][drawn[from]++]);
  }
}

/// The titles to swipe through, fetched a few at a time.
class TitleFeed extends ChangeNotifier {
  TitleFeed({required this.source, required this.libraries, this.shown = const {}, this.random});

  final TimedTitlesSource source;

  /// The ids of the libraries to draw from.
  final List<String> libraries;

  /// The ids of titles that had their turn on another day.
  final Set<String> shown;
  final math.Random? random;

  static const _first = 5;
  static const _batch = 10;

  /// How many are kept ready beyond the page in front.
  static const _reserve = 6;

  /// How much later a title comes that the line is too slow for now.
  static const _later = 12;

  List<MediaItem> get titles => _titles;
  List<MediaItem> _titles = const [];
  List<TimedTitle>? _order;
  int _taken = 0;
  int _reached = 0;
  bool _busy = false;
  bool _failed = false;
  bool _disposed = false;
  final Set<String> _putOff = {};

  bool get failed => _failed;

  /// Whether there is nothing in these libraries to show.
  bool get isEmpty => !_busy && !_failed && _order != null && _titles.isEmpty;

  Future<void> load() => _more(_first);

  /// The page of the title at [index] is in front.
  void reach(int index) {
    _reached = math.max(_reached, index);
    if (_titles.length - index <= _reserve) _more(_batch);
  }

  Future<void> _more(int count) async {
    if (_busy) return;
    _busy = true;
    if (_failed) {
      _failed = false;
      notifyListeners();
    }
    try {
      final order = _order ??= swipeOrder(
        await Future.wait([
          for (final library in libraries) source.fetchTimedTitles([library]),
        ]),
        shown: shown,
        random: random,
      );
      var added = false;
      while (!added && _taken < order.length) {
        final ids = [for (final title in order.skip(_taken).take(count)) title.id];
        final found = await source.fetchTitlesById(ids);
        if (_disposed) return;
        _taken += ids.length;
        final shown = [
          for (final title in found)
            if (title.heroArtCandidates(containerAspectRatio: 16 / 9).isNotEmpty) title,
        ];
        added = shown.isNotEmpty;
        _titles = [..._titles, ...shown];
      }
    } catch (error, stackTrace) {
      appLogger.w('Swipe: no titles', error: error, stackTrace: stackTrace);
      _failed = _titles.isEmpty;
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Lets others go before [title], once: it is too large for the line as it
  /// is now. Not when its page may be in sight already.
  void putOff(MediaItem title) {
    final from = _titles.indexOf(title);
    if (from <= _reached + 1 || from == _titles.length - 1 || !_putOff.add(title.globalKey)) return;
    final titles = [..._titles]..removeAt(from);
    titles.insert(math.min(from + _later, titles.length), title);
    _titles = titles;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
