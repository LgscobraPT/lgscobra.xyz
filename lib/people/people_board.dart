import 'dart:async';

import 'package:flutter/widgets.dart';

import '../media/media_item.dart';
import '../mixins/disposable_change_notifier_mixin.dart';
import '../profiles/viewer_history.dart';
import '../utils/app_logger.dart';
import 'people.dart';
import 'people_source.dart';
import 'person_look.dart';
import 'scenes.dart';

/// Everyone on the server and what they are doing, for the open profile.
///
/// Asks the server only while a page that shows it is on screen ([watch]) and
/// the app is in front.
class PeopleBoard extends ChangeNotifier with DisposableChangeNotifierMixin, WidgetsBindingObserver {
  PeopleBoard({required this.profileId, required this._source, required this._store}) {
    WidgetsBinding.instance.addObserver(this);
    // The server learns with this which profile the device is on, whichever
    // page opens first.
    _first = Timer(const Duration(seconds: 4), () => unawaited(refresh()));
  }

  final String profileId;
  final PeopleSource? Function() _source;
  final ViewerStore? Function() _store;

  /// A title that could not be found is asked for again after this.
  static const _missingFor = Duration(minutes: 10);

  static const _publicKey = 'public';

  /// Where the choice to be private is kept. The add-on reads it there.
  static String rowIdFor(String profileId) => 'privacy-${ViewerHistory.isViewer(profileId) ? profileId : 'main'}';

  List<Person>? _people;
  bool? _available;
  String? _version;
  bool _failed = false;
  DateTime _askedAt = DateTime.now();
  final Map<String, MediaItem> _titles = {};
  final Map<String, DateTime> _missing = {};
  final List<Duration> _watchers = [];
  Timer? _first;
  Timer? _next;
  Future<void>? _asking;

  /// Null until the server has answered.
  List<Person>? get people => _people;

  /// Whether the server has the add-on; null until it has answered.
  bool? get isAvailable => _available;

  /// Whether that add-on is older than the pages of this app, which then leave
  /// some of themselves out.
  bool get isOutdated => _version != null && _isBefore(_version!, addOnVersion);

  /// Whether pages can be made one's own there: since 1.1.
  bool get keepsLooks => _version == null || !_isBefore(_version!, '1.1.0');

  /// Whether it cuts scenes for the top of a page: since 1.3.
  bool get cutsScenes => _version == null || !_isBefore(_version!, '1.3.0');

  /// Where those scenes come from; null when it cuts none.
  SceneSource? get scenes => switch (_source()) {
    final SceneSource source when cutsScenes && (_available ?? false) => source,
    _ => null,
  };

  /// The version of the add-on that this app was made with.
  static const addOnVersion = '1.3.0';

  static bool _isBefore(String a, String b) {
    List<int> parts(String version) => [for (final part in version.split('.')) int.tryParse(part) ?? 0];
    final left = parts(a);
    final right = parts(b);
    for (var i = 0; i < right.length; i++) {
      final mine = i < left.length ? left[i] : 0;
      if (mine != right[i]) return mine < right[i];
    }
    return false;
  }

  /// Whether the last question went unanswered.
  bool get hasFailed => _failed;

  /// When [people] was true, to tell how far everyone is by now.
  DateTime get askedAt => _askedAt;

  Person? get me => _people?.where((person) => person.isMe).firstOrNull;

  /// The others who are watching, those who paused at the end.
  List<Person> get watching => [
    for (final paused in const [false, true])
      for (final person in _people ?? const <Person>[])
        if (person.now?.isPaused == paused && !person.isMe) person,
  ];

  MediaItem? titleOf(String? itemId) => _titles[itemId];

  /// Takes in a title someone just chose, so that the page knows it at once.
  void meet(MediaItem title) => _titles[title.id] = title;

  /// The series of an episode, any other title itself. Of episodes that were
  /// watched only on someone's page ([profileOf]).
  MediaItem? wholeTitleOf(String itemId) {
    final title = _titles[itemId];
    return _titles[title?.grandparentId] ?? title;
  }

  /// Keeps the board current while whoever asked is on screen. Call the answer
  /// to stop.
  VoidCallback watch(Duration every) {
    _watchers.add(every);
    if (_available == false) {
      // Once for every look: it may have been turned on since.
      _next = Timer(Duration.zero, () => unawaited(refresh()));
    } else {
      _plan(soon: DateTime.now().difference(_askedAt) > every || _people == null);
    }
    var watching = true;
    return () {
      if (!watching) return;
      watching = false;
      _watchers.remove(every);
      _plan();
    };
  }

  bool get _inFront => switch (WidgetsBinding.instance.lifecycleState) {
    null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
    _ => false,
  };

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _plan(soon: state == AppLifecycleState.resumed);

  void _plan({bool soon = false}) {
    _next?.cancel();
    _next = null;
    if (isDisposed || _watchers.isEmpty || !_inFront || _available == false) return;
    final every = _watchers.reduce((a, b) => a < b ? a : b);
    _next = Timer(soon ? Duration.zero : every, () => unawaited(refresh()));
  }

  Future<void> refresh() => _asking ??= _refresh().whenComplete(() {
    _asking = null;
    _plan();
  });

  Future<void> _refresh() async {
    _first?.cancel();
    final source = _source();
    if (source == null) return;
    try {
      final people = await source.fetchPeople();
      final asked = DateTime.now();
      if (people != null) {
        await _loadTitles(source, [
          for (final person in people) ...[?person.now?.itemId, ?person.latest?.itemId],
        ]);
      }
      if (isDisposed) return;
      _available = people != null;
      _people = people;
      _version = source.peopleVersion;
      _askedAt = asked;
      _failed = false;
    } catch (error, stackTrace) {
      appLogger.w('People could not be loaded', error: error, stackTrace: stackTrace);
      _failed = true;
    }
    safeNotifyListeners();
  }

  /// Someone's page with the titles on it. Null when they are gone.
  Future<PersonProfile?> profileOf(String id) async {
    final source = _source();
    if (source == null) throw StateError('No server to ask about people');
    final profile = await source.fetchPersonProfile(id);
    if (profile != null) {
      await _loadTitles(source, [
        ?profile.person.now?.itemId,
        ?profile.person.latest?.itemId,
        ?profile.person.banner?.itemId,
        for (final place in profile.series) ...[place.seriesId, place.episodeId],
        for (final title in profile.recent) title.itemId,
        ...profile.favorites,
        ...profile.shared,
        ...profile.picks,
        ...profile.tips,
      ]);
      await _loadTitles(source, [for (final title in profile.recent) ?_titles[title.itemId]?.grandparentId]);
    }
    return profile;
  }

  Future<void> _loadTitles(PeopleSource source, Iterable<String> ids) async {
    final now = DateTime.now();
    _missing.removeWhere((_, since) => now.difference(since) > _missingFor);
    final wanted = {
      for (final id in ids)
        if (!_titles.containsKey(id) && !_missing.containsKey(id)) id,
    };
    if (wanted.isEmpty) return;
    final found = await source.fetchTitles(wanted.toList());
    _titles.addAll(found);
    for (final id in wanted) {
      if (!found.containsKey(id)) _missing[id] = now;
    }
  }

  /// Shows or hides the open profile from everyone else. Throws when the
  /// server could not be told: a person who thinks they are hidden has to be.
  Future<void> setPublic(bool public) async {
    final store = _store();
    if (store == null) throw StateError('No server to keep the choice');
    await store.writeViewerRow(rowIdFor(profileId), {_publicKey: '$public'});
    await _asking;
    await refresh();
  }

  static String _lookRowFor(String profileId) => 'look-${ViewerHistory.isViewer(profileId) ? profileId : 'main'}';

  /// How the open profile made its page.
  Future<PersonLook> look() async {
    final store = _store();
    if (store == null) throw StateError('No server that keeps the page');
    return PersonLook.fromRow(await store.readViewerRow(_lookRowFor(profileId)));
  }

  /// Changes how the open profile's page looks, from how it stands on the
  /// server: another device may have changed it since.
  Future<PersonLook> changeLook(PersonLook Function(PersonLook look) change) async {
    final store = _store();
    if (store == null) throw StateError('No server that keeps the page');
    final look = change(await this.look());
    await store.writeViewerRow(_lookRowFor(profileId), look.toRow());
    await _asking;
    await refresh();
    return look;
  }

  /// Takes a film or a series off the open profile's page.
  Future<void> takeOff(String itemId) =>
      changeLook((look) => look.copyWith(removed: {...look.removed, itemId: DateTime.now().millisecondsSinceEpoch}));

  Future<void> putBack(Iterable<String> itemIds) =>
      changeLook((look) => look.copyWith(removed: {...look.removed}..removeWhere((id, _) => itemIds.contains(id))));

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _first?.cancel();
    _next?.cancel();
    super.dispose();
  }
}
