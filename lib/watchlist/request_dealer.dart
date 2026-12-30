import 'dart:math';

import '../media/media_kind.dart';
import '../models/catalog/catalog_item.dart';
import '../services/seerr/seerr_client.dart';
import '../utils/app_logger.dart';
import 'pile_choice.dart';
import 'request_desk.dart';

typedef TitlePage = ({List<CatalogItem> items, bool more});

/// One list of titles that is walked from its first page to its last.
class _Lane {
  _Lane(this.kind, {required this.order, required this.genre, required this.weight, required this.firstOpen})
    : next = firstOpen;

  final BrowseKind kind;
  final SeerrOrder order;
  final int? genre;

  /// How often it is dealt from, next to the others of its kind.
  final int weight;

  /// The first page that still has a title without an answer. The next visit
  /// begins there.
  int firstOpen;
  int next;
  bool ended = false;

  /// What was dealt from each page.
  final Map<int, Set<String>> dealt = {};

  String get name => nameOf(kind, order, genre);

  static String nameOf(BrowseKind kind, SeerrOrder order, int? genre) =>
      [kind.name, ?genre, if (genre == null || order != SeerrOrder.popular) order.name].join('/');
}

/// Deals titles nobody has said yes or no to, and does not run out before
/// Jellyseerr does.
///
/// Popular, well rated and new titles are mixed and followed page by page;
/// once those are through, every genre is. No title is dealt twice.
///
/// Where genres were chosen, one card in [surpriseEvery] comes from outside
/// them: something new that nobody would have looked for.
class RequestDealer {
  RequestDealer({
    required this.browse,
    required this.genres,
    required this.wanted,
    required this.answered,
    required List<String> places,
    required this.savePlaces,
    this.choice = const PileChoice(),
    Random? random,
  }) : _random = random ?? Random(),
       _dealt = {},
       _keepsPlaces = true,
       _places = {
         for (final place in places)
           if (place.split('=') case [final name, final page]) name: int.tryParse(page) ?? 1,
       } {
    for (final MapEntry(key: kind, value: ids) in choice.lists.entries) {
      _lanes[kind] = [
        for (final int? genre in ids.isEmpty ? const <int?>[null] : ids) ...[
          _lane(kind, genre: genre, weight: 6),
          _lane(kind, genre: genre, order: SeerrOrder.bestRated, weight: 3),
          _lane(kind, genre: genre, order: SeerrOrder.newest, weight: 1),
        ],
      ];
      if (ids.isNotEmpty) _withGenres.add(kind);
    }
  }

  /// What [chosen] leaves out. It passes over the chosen genres, so how far it
  /// gets says nothing about what is left in a list.
  RequestDealer._outside(RequestDealer chosen)
    : browse = chosen.browse,
      genres = chosen.genres,
      answered = chosen.answered,
      savePlaces = chosen.savePlaces,
      wanted = ((item) => chosen.wanted(item) && !chosen.choice.genres.any((genre) => genre.has(item))),
      choice = PileChoice(only: chosen.choice.only),
      _random = chosen._random,
      _dealt = chosen._dealt,
      _keepsPlaces = false,
      _places = {...chosen._places} {
    for (final kind in choice.lists.keys) {
      _lanes[kind] = [
        _lane(kind, weight: 4),
        _lane(kind, order: SeerrOrder.bestRated, weight: 4),
        _lane(kind, order: SeerrOrder.newest, weight: 2),
      ];
    }
  }

  static const surpriseEvery = 8;

  /// TMDB, where the titles come from, answers no page after this one.
  static const lastPage = 500;
  final PileChoice choice;

  /// Throws when there is no answer.
  final Future<TitlePage> Function(BrowseKind kind, {int page, int? genre, SeerrOrder order}) browse;

  /// The ids of the genres of films or series.
  final Future<List<int>> Function(MediaKind kind) genres;

  /// Whether a title can be dealt at all.
  final bool Function(CatalogItem item) wanted;

  /// The keys of all titles that got a yes or a no, on earlier visits too.
  final Set<String> Function() answered;

  /// Keeps how far each list was followed.
  final void Function(List<String> places) savePlaces;

  final Random _random;
  final Map<String, int> _places;
  final Map<BrowseKind, List<_Lane>> _lanes = {};
  final Set<BrowseKind> _withGenres = {BrowseKind.anime};
  final Set<String> _dealt;
  final bool _keepsPlaces;

  late final _outside = RequestDealer._outside(this);
  final List<CatalogItem> _waiting = [];
  final Set<String> _surprises = {};

  /// Whether [item] comes from outside the chosen genres.
  bool isSurprise(CatalogItem item) => _surprises.contains(item.identityKey);

  _Lane _lane(BrowseKind kind, {SeerrOrder order = SeerrOrder.popular, int? genre, required int weight}) {
    final place = _places[_Lane.nameOf(kind, order, genre)] ?? 1;
    return _Lane(kind, order: order, genre: genre, weight: weight, firstOpen: place.clamp(1, lastPage));
  }

  /// The next cards; none when every list is through. Throws when nothing
  /// answers, which is not the end.
  Future<List<CatalogItem>> deal() async {
    final cards = await _deal();
    if (choice.genres.isEmpty) return cards;
    // The genres are through. What is left is still better than nothing.
    final wished = cards.isEmpty ? surpriseEvery : (cards.length / surpriseEvery).ceil();
    try {
      while (_waiting.length < wished) {
        final more = await _outside._deal();
        if (more.isEmpty) break;
        _waiting.addAll(more);
      }
    } catch (error) {
      if (cards.isEmpty) rethrow;
      appLogger.d('Requests: no surprises for the pile', error: error);
    }
    final answered = this.answered();
    final surprises = _waiting.take(wished).toList();
    _waiting.removeRange(0, surprises.length);
    surprises.removeWhere((item) => answered.contains(item.identityKey));
    _surprises.addAll(surprises.map((item) => item.identityKey));
    // Spread, and never the first thing after choosing a genre.
    for (final (index, item) in surprises.indexed) {
      final from = index * (surpriseEvery + 1) + 2;
      cards.insert(min(cards.length, from + _random.nextInt(surpriseEvery - 2)), item);
    }
    return cards;
  }

  Future<List<CatalogItem>> _deal() async {
    _savePlaces();
    while (true) {
      Object? failure;
      final lanes = <_Lane>[];
      for (final kind in _lanes.keys) {
        try {
          if (await _pick(kind) case final lane?) lanes.add(lane);
        } catch (error) {
          appLogger.d('Requests: no genres for the pile', error: error);
          failure = error;
        }
      }
      if (lanes.isEmpty) return failure == null ? [] : throw failure;
      final pages = await [
        for (final lane in lanes)
          () async {
            try {
              return await browse(lane.kind, page: lane.next, genre: lane.genre, order: lane.order);
            } catch (error) {
              appLogger.d('Requests: nothing for the pile from ${lane.name}', error: error);
              failure = error;
              return null;
            }
          }(),
      ].wait;
      if (pages.nonNulls.isEmpty) throw failure!;
      final answered = this.answered();
      final cards = <CatalogItem>[];
      for (final (index, lane) in lanes.indexed) {
        final page = pages[index];
        if (page != null) {
          final keys = lane.dealt[lane.next] = {};
          for (final item in page.items) {
            final key = item.identityKey;
            if (answered.contains(key) || !wanted(item)) continue;
            keys.add(key);
            if (_dealt.add(key)) cards.add(item);
          }
        }
        // The others did answer, so it is this page that is broken.
        lane.next++;
        if ((page != null && !page.more) || lane.next > lastPage) lane.ended = true;
      }
      if (cards.isNotEmpty) return cards..shuffle(_random);
      _savePlaces();
    }
  }

  /// A list of [kind] that is not through yet.
  Future<_Lane?> _pick(BrowseKind kind) async {
    final lanes = _lanes[kind]!;
    var open = lanes.where((lane) => !lane.ended).toList();
    if (open.isEmpty && !_withGenres.contains(kind)) {
      final ids = await genres(kind == BrowseKind.movies ? MediaKind.movie : MediaKind.show);
      _withGenres.add(kind);
      open = [for (final id in ids) _lane(kind, genre: id, weight: 1)];
      lanes.addAll(open);
    }
    if (open.isEmpty) return null;
    var at = _random.nextInt(open.fold(0, (sum, lane) => sum + lane.weight));
    return open.firstWhere((lane) => (at -= lane.weight) < 0);
  }

  void _savePlaces() {
    if (!_keepsPlaces) return;
    final answered = this.answered();
    var moved = false;
    for (final lane in _lanes.values.expand((lanes) => lanes)) {
      while (true) {
        final keys = lane.dealt[lane.firstOpen];
        if (keys == null || !answered.containsAll(keys)) break;
        lane.dealt.remove(lane.firstOpen++);
        moved = true;
      }
      // Through to the end: what has become popular since is on the first pages.
      final through = lane.ended && lane.firstOpen >= lane.next;
      _places[lane.name] = through ? 1 : lane.firstOpen;
    }
    if (!moved) return;
    savePlaces([
      for (final MapEntry(:key, :value) in _places.entries)
        if (value > 1) '$key=$value',
    ]);
  }
}
