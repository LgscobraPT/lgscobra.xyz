import '../media/media_item.dart';
import '../media/media_kind.dart';
import '../media/media_person.dart';
import 'search_wish.dart';
import 'title_index.dart';

/// What the server said about a search, on top of what this device knows.
class ServerWord {
  const ServerWord({
    this.found = const [],
    this.people = const [],
    this.alsoKnownAs = const [],
    this.personTitles,
    this.person,
    this.alike,
  });

  /// Everything whose name holds what was typed, episodes included.
  final List<MediaItem> found;
  final List<MediaPerson> people;

  /// Titles that go by what was typed elsewhere: another language, mostly.
  final List<MediaItem> alsoKnownAs;

  /// The person the words are about, and what they are in.
  final MediaPerson? person;
  final List<MediaItem>? personTitles;

  /// Titles like the one that was named.
  final List<MediaItem>? alike;

  /// What is still true of it now that [text] is typed, until the server has
  /// answered that too.
  ServerWord still(String text) {
    final typed = SearchText(text);
    final person = this.person;
    final same = person != null && typed.fits(person.name) >= SearchText.whole;
    return ServerWord(
      found: [
        for (final item in found)
          if (SearchAnswer._fit(typed, item) >= SearchText.whole) item,
      ],
      people: [
        for (final person in people)
          if (typed.fits(person.name) >= SearchText.whole) person,
      ],
      person: same ? person : null,
      personTitles: same ? personTitles : null,
    );
  }

  ServerWord copyWith({List<MediaItem>? alsoKnownAs}) => ServerWord(
    found: found,
    people: people,
    alsoKnownAs: alsoKnownAs ?? this.alsoKnownAs,
    person: person,
    personTitles: personTitles,
    alike: alike,
  );
}

/// What a search is answered with, in the order of the page: first the one
/// title or person that is meant, or all that was wished for, then whatever
/// else fits the words.
class SearchAnswer {
  const SearchAnswer._({
    this.wish,
    this.wished = const [],
    this.alikeTo,
    this.wishedPerson,
    this.best,
    this.person,
    this.personTitles = const [],
    this.titles = const [],
    this.nearly = false,
    this.episodes = const [],
    this.others = const [],
    this.people = const [],
  });

  static const none = SearchAnswer._();

  factory SearchAnswer.of(String text, {TitleIndex? index, ServerWord word = const ServerWord(), DateTime? now}) {
    final typed = SearchText(text);
    if (typed.isEmpty) return none;
    final wish = SearchWish.of(text, now: now);
    final own = index?.find(typed) ?? const <TitleFind>[];

    // The server's own finds join in where this device did not have them.
    final fits = <String, double>{};
    final items = <String, MediaItem>{};
    void take(MediaItem item, double fit) {
      if (fit <= (fits[item.globalKey] ?? -1)) return;
      fits[item.globalKey] = fit;
      items.putIfAbsent(item.globalKey, () => item);
    }

    for (final (:title, :fit) in own) {
      take(title.item, fit);
    }
    final rest = <MediaItem>[];
    for (final item in word.found) {
      if (_isTitle(item)) {
        final known = index?[item.id];
        take(known?.item ?? item, known?.fits(typed) ?? _fit(typed, item));
      } else {
        rest.add(item);
      }
    }
    // What the server found by name leaves no need for near misses.
    final sure = fits.values.any((fit) => fit >= SearchText.whole);
    for (final item in word.alsoKnownAs) {
      take(index?[item.id]?.item ?? item, sure ? SearchText.whole : SearchText.begins);
    }
    final certain = sure || word.alsoKnownAs.isNotEmpty;
    final order = {for (final (place, key) in fits.keys.indexed) key: place};
    final byServer = {for (final item in word.found) item.globalKey};
    final ranked =
        [
          for (final MapEntry(:key, value: fit) in fits.entries)
            if (!certain || fit >= SearchText.whole || byServer.contains(key)) key,
        ]..sort((a, b) {
          final byFit = fits[b]!.compareTo(fits[a]!);
          // The device's own order knows which one is better known.
          return (fits[a]! - fits[b]!).abs() < 12 ? order[a]!.compareTo(order[b]!) : byFit;
        });
    final titles = [for (final key in ranked) items[key]!];
    final top = ranked.isEmpty ? 0.0 : fits[ranked.first]!;

    final (wished, wishedPerson) = _wished(wish, top: top, index: index, word: word);
    MediaItem? alikeTo;
    if (wish.asksForAlike) alikeTo = index?.find(SearchText(wish.rest), limit: 1).firstOrNull?.title.item;

    // A person is meant when no title carries the name.
    final personFit = word.person == null ? 0.0 : typed.fits(word.person!.name);
    final meansPerson = wish.isEmpty && personFit > top;
    final inWished = {for (final item in wished) item.globalKey};
    final personTitles = meansPerson ? word.personTitles ?? const <MediaItem>[] : const <MediaItem>[];

    // One title is lifted out when the words are its name, or hardly anything
    // else fits.
    final lifts = !meansPerson && titles.isNotEmpty && (wished.isEmpty || top >= SearchText.exact);
    final best = lifts && (top >= SearchText.begins || titles.length == 1 || typed.isLong && top >= SearchText.whole)
        ? titles.first
        : null;
    final shown = {...inWished, ?best?.globalKey, for (final item in personTitles) item.globalKey};
    return SearchAnswer._(
      wish: wished.isEmpty ? null : wish,
      wished: [
        for (final item in wished)
          if (item.globalKey != best?.globalKey) item,
      ],
      alikeTo: wished.isEmpty ? null : alikeTo,
      wishedPerson: wishedPerson,
      best: best,
      person: meansPerson ? word.person : null,
      personTitles: personTitles,
      titles: [
        for (final item in titles)
          if (!shown.contains(item.globalKey)) item,
      ],
      nearly: !certain,
      episodes: [
        for (final item in rest)
          if (item.kind == MediaKind.episode) item,
      ],
      others: [
        for (final item in rest)
          if (item.kind != MediaKind.episode) item,
      ],
      people: [
        for (final person in word.people)
          if (!meansPerson || person.id != word.person?.id) person,
      ],
    );
  }

  /// The same answer with other copies of its titles.
  SearchAnswer map(MediaItem Function(MediaItem item) renew) => SearchAnswer._(
    wish: wish,
    wished: wished.map(renew).toList(),
    alikeTo: alikeTo,
    wishedPerson: wishedPerson,
    best: best == null ? null : renew(best!),
    person: person,
    personTitles: personTitles.map(renew).toList(),
    titles: titles.map(renew).toList(),
    nearly: nearly,
    episodes: episodes.map(renew).toList(),
    others: others.map(renew).toList(),
    people: people,
  );

  static bool _isTitle(MediaItem item) => item.kind == MediaKind.movie || item.kind == MediaKind.show;

  static double _fit(SearchText typed, MediaItem item) {
    final byName = typed.fits(item.title);
    final byOriginal = typed.fits(item.originalTitle);
    return byName > byOriginal ? byName : byOriginal;
  }

  /// All that [wish] asks for, with the person it names.
  static (List<MediaItem>, MediaPerson?) _wished(
    SearchWish wish, {
    required double top,
    required TitleIndex? index,
    required ServerWord word,
  }) {
    if (wish.isEmpty || index == null) return (const [], null);
    if (wish.rest.isEmpty) return ([for (final title in wish.pick(index.titles)) title.item], null);
    // "Family Guy" is no wish for something with the family.
    if (top >= SearchText.whole) return (const [], null);
    if (wish.asksForAlike) {
      final like = index.find(SearchText(wish.rest), limit: 1).firstOrNull?.title;
      final alike = [
        for (final item in word.alike ?? const <MediaItem>[])
          if (index[item.id] case final title? when title != like && wish.fits(title)) title,
      ];
      if (like != null) _sortByLikeness(alike, like);
      return ([for (final title in alike) title.item], null);
    }
    final named = [
      for (final (:title, :fit) in index.find(SearchText(wish.rest)))
        if (fit >= SearchText.whole && wish.fits(title)) title.item,
    ];
    if (named.isNotEmpty) return (named, null);
    final person = word.person;
    if (person == null || SearchText(wish.rest).fits(person.name) <= 0) return (const [], null);
    final theirs = [for (final item in word.personTitles ?? const <MediaItem>[]) ?index[item.id]];
    return ([for (final title in wish.pick(theirs)) title.item], person);
  }

  /// The server knows which titles are alike, but not which ones the most.
  static void _sortByLikeness(List<SearchTitle> titles, SearchTitle like) {
    double likeness(SearchTitle title) {
      final shared = title.genres.where(like.genres.contains).length;
      final all = {...title.genres, ...like.genres}.length;
      return (all == 0 ? 0 : shared / all * 10) + (title.item.kind == like.item.kind ? 1 : 0) + title.weight * 0.4;
    }

    final scores = {for (final title in titles) title: likeness(title)};
    titles.sort((a, b) => scores[b]!.compareTo(scores[a]!));
  }

  /// Set when [wished] is what the words asked for.
  final SearchWish? wish;
  final List<MediaItem> wished;
  final MediaItem? alikeTo;
  final MediaPerson? wishedPerson;

  final MediaItem? best;

  final MediaPerson? person;
  final List<MediaItem> personTitles;

  /// Other films and series.
  final List<MediaItem> titles;

  /// Nothing goes by that name; [titles] and [best] come close to it.
  final bool nearly;
  final List<MediaItem> episodes;

  /// Collections, music and the like.
  final List<MediaItem> others;
  final List<MediaPerson> people;

  bool get isEmpty =>
      best == null &&
      person == null &&
      wished.isEmpty &&
      titles.isEmpty &&
      episodes.isEmpty &&
      others.isEmpty &&
      people.isEmpty;

  /// The title whose picture lights the page.
  MediaItem? get scene => best ?? wished.firstOrNull ?? personTitles.firstOrNull;

  /// All of it, in the order of the page.
  List<MediaItem> get items => [?best, ...wished, ...personTitles, ...titles, ...episodes, ...others];
}
