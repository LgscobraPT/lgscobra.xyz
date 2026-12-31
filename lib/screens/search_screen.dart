import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../exceptions/media_server_exceptions.dart';
import '../focus/focusable_text_field.dart';
import '../focus/input_mode_tracker.dart';
import '../i18n/strings.g.dart';
import '../media/ids.dart';
import '../media/media_item.dart';
import '../media/media_item_merge.dart';
import '../media/media_kind.dart';
import '../media/media_library.dart';
import '../media/media_person.dart';
import '../media/media_server_client.dart';
import '../media/search_hit.dart';
import '../mixins/debounced_media_search.dart';
import '../mixins/mounted_set_state_mixin.dart';
import '../mixins/refreshable.dart';
import '../mixins/tab_visibility_aware.dart';
import '../models/catalog/catalog_item.dart';
import '../providers/hidden_libraries_provider.dart';
import '../providers/libraries_provider.dart';
import '../providers/multi_server_provider.dart';
import '../search/recent_searches.dart';
import '../search/search_answer.dart';
import '../search/search_catalog.dart';
import '../search/search_questions.dart';
import '../search/search_wish.dart';
import '../search/title_index.dart';
import '../services/data_aggregation_service.dart';
import '../theme/mono_tokens.dart';
import '../utils/app_logger.dart';
import '../utils/focus_utils.dart';
import '../utils/media_navigation_helper.dart';
import '../utils/media_server_http_client.dart';
import '../utils/platform_detector.dart';
import '../utils/provider_extensions.dart';
import '../utils/snackbar_helper.dart';
import '../watchlist/library_titles.dart';
import '../watchlist/request_desk.dart';
import '../watchlist/watchlist_entry.dart';
import '../widgets/desktop_app_bar.dart';
import '../widgets/focusable_tab_chip.dart';
import '../widgets/home_stage.dart';
import '../widgets/hover_preview.dart';
import '../widgets/loading_indicator_box.dart';
import '../widgets/search_input_field.dart';
import 'libraries/state_messages.dart';
import 'main_screen.dart';
import 'search/search_results.dart';
import 'search/search_start.dart';

/// One field for everything: what is typed is answered from the list of titles
/// on this device at once, and by the server a moment later. Before anything is
/// typed the page suggests something.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen>
    with
        Refreshable,
        ManualRefreshable,
        FullRefreshable,
        SearchInputFocusable,
        FocusableTab,
        TabVisibilityAware,
        MountedSetStateMixin,
        DebouncedMediaSearch<SearchScreen, SearchHit> {
  String? _focusResultsForQuery;
  final _tvTextInputController = TvTextInputController();
  final _scroll = ScrollController();
  AbortController? _activeSearchAbort;
  ({String query, ServerWord word, SearchAggregationResult? result})? _pendingSearchOutcome;

  /// Every title of the server, so that most of an answer needs no server.
  late final SearchCatalog _catalog = SearchCatalog(source: _titlesSource, libraries: _searchedLibraries);

  /// What is typed, without the spaces around it.
  String _typed = '';

  /// What the server last said, and about which words.
  ServerWord _word = const ServerWord();
  String _wordFor = '';

  SearchAnswer _answer = SearchAnswer.none;

  /// Titles that were read again since the answer was given, by global key.
  final Map<String, MediaItem> _renewed = {};

  /// Filter over the current answer: everything, one media kind, or only
  /// people.
  _SearchFilter _selectedFilter = const _AllResults();
  List<MediaKind> _candidateKinds = const [];
  late final FocusNode _allChipFocusNode = FocusNode(debugLabel: 'SearchKindChipAll');
  late final FocusNode _peopleChipFocusNode = FocusNode(debugLabel: 'SearchPeopleChip');
  final Map<MediaKind, FocusNode> _kindChipFocusNodes = {};

  /// What the query finds beyond the server, to be asked for there.
  static const _mostElsewhere = 8;
  List<CatalogItem> _elsewhere = const [];

  /// The page before anything is typed.
  static const _fewestTrending = 5;
  static const _mostWanted = 14;
  List<SearchTitle> _popular = const [];
  bool _trending = false;
  List<SearchIdea> _ideas = const [];
  List<CatalogItem> _wanted = const [];
  final StageRotation _popularTurns = StageRotation(dwell: const Duration(seconds: 6));

  /// The mouse or the keyboard is on one of the popular titles.
  bool _popularHeld = false;

  /// The title whose picture lights the page. Follows the typing with a little
  /// distance, or every letter would bring another one.
  static const _sceneDelay = Duration(milliseconds: 220);
  final ValueNotifier<_Scene?> _scene = ValueNotifier(null);
  Timer? _sceneTimer;

  bool _shown = true;
  DateTime _shownAt = DateTime.now();

  HiddenLibrariesProvider? _hiddenLibraries;
  LibrariesProvider? _libraries;
  Set<String> _lastSeenHiddenKeys = const {};

  @override
  void initState() {
    super.initState();
    searchController.addListener(_onTyped);
    _popularTurns.index.addListener(_updateScene);
    WidgetsBinding.instance.addPostFrameCallback((_) => _focusField());
    _libraries = context.read<LibrariesProvider?>()?..addListener(_loadTitles);
    unawaited(_bindHiddenLibraries());
  }

  @override
  void dispose() {
    _hiddenLibraries?.removeListener(_onHiddenLibrariesChanged);
    _libraries?.removeListener(_loadTitles);
    _sceneTimer?.cancel();
    _popularTurns.dispose();
    _scene.dispose();
    _scroll.dispose();
    _allChipFocusNode.dispose();
    _peopleChipFocusNode.dispose();
    for (final node in _kindChipFocusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  // The titles of the server

  SearchTitlesSource? _titlesSource() => context
      .read<MultiServerProvider?>()
      ?.serverManager
      .visibleOnlineClients
      .values
      .whereType<SearchTitlesSource>()
      .firstOrNull;

  List<MediaLibrary> _searchedLibraries() {
    final hidden = _hiddenLibraries?.hiddenLibraryKeys ?? const <String>{};
    return [
      for (final library in context.read<LibrariesProvider?>()?.libraries ?? const <MediaLibrary>[])
        if (library.kind == MediaKind.movie || library.kind == MediaKind.show)
          if (!library.hidden && !hidden.contains(library.globalKey)) library,
    ];
  }

  void _loadTitles({bool again = false}) {
    if (!mounted || _hiddenLibraries == null) return;
    unawaited(
      _catalog.load(again: again).then((fresh) {
        if (!mounted || !fresh) return;
        setState(() {
          _renewed.clear();
          _prepareStart();
          if (_typed.isNotEmpty) _answerNow();
        });
        _updateScene();
        _updateTurns();
      }),
    );
  }

  void _prepareStart() {
    final index = _catalog.index;
    if (index == null) return;
    final now = DateTime.now();
    _popular = SearchIdeas.popular(index, now: now);
    _trending = _popular.where((title) => title.reads > 0).length >= _fewestTrending;
    _ideas = SearchIdeas.of(index, now: now, limit: 12, taken: [for (final title in _popular) title.item.id]);
  }

  /// Popular titles the server does not have. Only for those who can ask for
  /// them.
  Future<void> _loadWanted() async {
    final desk = context.read<RequestDesk?>();
    final server = context.read<ServerTitles?>();
    if (desk == null || server == null || _wanted.isNotEmpty) return;
    try {
      if (!await desk.connect()) return;
      final (trending, library) = await (desk.trending(), server.load()).wait;
      if (!mounted || library == null) return;
      setState(() => _wanted = _notOnServer(trending, library).take(_mostWanted).toList());
    } catch (error) {
      appLogger.d('Popular titles beyond the server could not be loaded', error: error);
    }
  }

  static Iterable<CatalogItem> _notOnServer(List<CatalogItem> items, LibraryTitles? library) => items.where(
    (item) =>
        standingOf(item.serverState) != RequestStanding.onServer &&
        library?.find(WatchlistEntry.fromCatalogItem(item)) == null,
  );

  /// Re-run the visible query when a library is hidden or unhidden while
  /// results are on screen. The listener is attached only after the provider
  /// has hydrated, so its initial load notification cannot race the first
  /// query — which awaits that same hydration — into running twice.
  Future<void> _bindHiddenLibraries() async {
    final hiddenLibraries = context.read<HiddenLibrariesProvider>();
    await hiddenLibraries.ensureInitialized();
    if (!mounted) return;
    _lastSeenHiddenKeys = Set.of(hiddenLibraries.hiddenLibraryKeys);
    _hiddenLibraries = hiddenLibraries..addListener(_onHiddenLibrariesChanged);
    _loadTitles();
    unawaited(_loadWanted());
  }

  void _onHiddenLibrariesChanged() {
    final hiddenLibraries = _hiddenLibraries;
    if (hiddenLibraries == null || !mounted) return;
    final currentKeys = hiddenLibraries.hiddenLibraryKeys;
    if (currentKeys.length == _lastSeenHiddenKeys.length && currentKeys.containsAll(_lastSeenHiddenKeys)) {
      return;
    }
    _lastSeenHiddenKeys = Set.of(currentKeys);
    _loadTitles();
    final query = searchController.text.trim();
    if (query.isEmpty || !hasSearched) return;
    unawaited(runSearch(query));
  }

  @override
  void onTabShown() {
    _shown = true;
    _shownAt = DateTime.now();
    _loadTitles();
    unawaited(_loadWanted());
    _updateTurns();
  }

  @override
  void onTabHidden() {
    _shown = false;
    _updateTurns();
  }

  // The answer

  void _onTyped() {
    if (!mounted) return;
    final text = searchController.text.trim();
    if (text == _typed) return;
    final began = _typed.isEmpty || text.isEmpty;
    _typed = text;
    HoverPreview.waitForMouse();
    if (began && _scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      // Without the list of titles the last answer stays until the server has
      // a new one.
      if (text.isEmpty) {
        _answer = SearchAnswer.none;
      } else if (_catalog.index != null) {
        _answerNow();
        if (_wordFor != text) _elsewhere = const [];
      }
    });
    _updateScene();
    _updateTurns();
  }

  void _answerNow() {
    _answer = SearchAnswer.of(_typed, index: _catalog.index, word: _wordFor == _typed ? _word : _word.still(_typed));
    // A selected filter survives a refined query as long as it still has
    // something to show; otherwise it falls back to "All".
    _candidateKinds = _kindsIn(_answer.items);
    if (!_showFilterChips || !_hasCandidatesFor(_selectedFilter)) _selectedFilter = const _AllResults();
  }

  MediaItem _fresh(MediaItem item) => _renewed[item.globalKey] ?? item;

  /// Nothing more is coming for what is typed.
  bool get _settled => hasSearched && !isSearching && !isSearchPending;

  String? get _story {
    final best = _answer.best;
    return best == null ? null : _fresh(best).summary;
  }

  @override
  String get searchDebugLabel => 'Search';

  @override
  Future<List<SearchHit>> performSearchQuery(String query) async {
    final multiServerProvider = Provider.of<MultiServerProvider>(context, listen: false);
    if (!multiServerProvider.hasConnectedServers) {
      throw const _SearchUnavailableException();
    }

    // Hidden-library keys must be hydrated before the first query, or a cold
    // start would filter nothing. Read before any await: the profile subtree
    // can be torn down mid-search.
    final hiddenLibraries = context.read<HiddenLibrariesProvider>();
    await hiddenLibraries.ensureInitialized();
    if (!mounted) return const [];

    final abort = AbortController();
    _activeSearchAbort = abort;
    try {
      // Only the list of titles can grant a wish.
      if (_catalog.index == null && !SearchWish.of(query).isEmpty) {
        await _catalog.load().timeout(const Duration(seconds: 8), onTimeout: () => false);
        abort.throwIfAborted();
      }
      final questions = SearchQuestions(
        clients: () => multiServerProvider.serverManager.visibleOnlineClients.values,
        search: (query, abort) => multiServerProvider.aggregationService.searchAcrossServers(
          query,
          hiddenLibraryKeys: hiddenLibraries.hiddenLibraryKeys,
          abort: abort,
        ),
      );
      final (:word, :result) = await questions.ask(query, index: _catalog.index, abort: abort);
      abort.throwIfAborted();
      if (result != null && result.succeededServerIds.isEmpty && result.failedServerIds.isNotEmpty) {
        throw const _SearchUnavailableException();
      }
      if (result != null && result.succeededServerIds.isEmpty && result.cancelledServerIds.isNotEmpty) {
        throw MediaServerHttpException(
          type: MediaServerHttpErrorType.cancelled,
          message: 'Search was cancelled before any server completed',
        );
      }
      _pendingSearchOutcome = (query: query, word: word, result: result);
      final answer = SearchAnswer.of(query, index: _catalog.index, word: word);
      return [
        for (final item in answer.items) MediaSearchHit(item),
        for (final person in [?answer.person, ...answer.people]) PersonSearchHit(person),
      ];
    } finally {
      if (identical(_activeSearchAbort, abort)) _activeSearchAbort = null;
    }
  }

  /// Looks for [query] among titles the server does not have. Comes after the
  /// server's own answer and never holds it up.
  ///
  /// A title the server does have, found by that name out there, goes by it in
  /// another language: "O Senhor dos Anéis" is there as The Lord of the Rings.
  Future<void> _searchElsewhere(String query) async {
    final desk = context.read<RequestDesk?>();
    final server = context.read<ServerTitles?>();
    if (desk == null || server == null) return;
    final wish = _answer.wish;
    if (wish != null && wish.rest.isEmpty) return;
    try {
      if (!await desk.connect() || !mounted || query != lastSearchedQuery) return;
      final (found, library) = await (desk.search(query), server.load()).wait;
      if (!mounted || query != lastSearchedQuery || query != _typed) return;
      final index = _catalog.index;
      final known = [
        for (final item in found.take(3))
          if (library?.find(WatchlistEntry.fromCatalogItem(item)) case final title?) ?index?[title.id]?.item,
      ];
      setState(() {
        _elsewhere = _notOnServer(found, library).take(_mostElsewhere).toList();
        if (known.isNotEmpty && wish == null) {
          _word = _word.copyWith(alsoKnownAs: known);
          _answerNow();
        }
      });
      _updateScene();
    } catch (error) {
      appLogger.d('Search beyond the server failed', error: error);
    }
  }

  @override
  void onSearchInvalidated() {
    _activeSearchAbort?.abort();
    _activeSearchAbort = null;
    _pendingSearchOutcome = null;
  }

  @override
  void onSearchError(Object error) {
    _focusResultsForQuery = null;
    _pendingSearchOutcome = null;
    _word = const ServerWord();
    _wordFor = _typed;
    _elsewhere = const [];
    if (_catalog.index == null) {
      _answer = SearchAnswer.none;
      _resetFilter();
    } else {
      _answerNow();
    }
    final message = error is _SearchUnavailableException
        ? t.errors.searchUnavailable
        : t.errors.searchFailed(error: error);
    showErrorSnackBar(context, message);
  }

  @override
  void onSearchCleared() {
    _word = const ServerWord();
    _wordFor = '';
    _answer = SearchAnswer.none;
    _elsewhere = const [];
    _focusResultsForQuery = null;
    _pendingSearchOutcome = null;
    _resetFilter();
  }

  @override
  void onSearchCompleted(String query, List<SearchHit> results) {
    final outcome = _pendingSearchOutcome;
    _pendingSearchOutcome = null;
    if (outcome == null || outcome.query != query) return;
    // Committed alongside the results the pending setState renders: build has
    // not run yet.
    _word = outcome.word;
    _wordFor = query;
    _elsewhere = const [];
    _answerNow();
    _updateScene();
    unawaited(_searchElsewhere(query));

    if (outcome.result?.failedServerIds.isNotEmpty ?? false) {
      showAppSnackBar(context, t.messages.searchPartialResults);
    }

    if (_focusResultsForQuery == null || _focusResultsForQuery != query) return;
    _focusResultsForQuery = null;
    if (results.isEmpty) return;
    if (searchController.text.trim() != query) return; // user kept editing
    FocusUtils.requestFocusAfterBuild(this, firstResultFocusNode);
  }

  /// OSK "Search" / hardware Enter on TV additionally focuses the results
  /// when the forced search lands.
  @override
  void handleSearchSubmit() {
    final query = searchController.text.trim();
    if (query.isEmpty) return;
    if (searchResults.isEmpty || isSearching || query != lastSearchedQuery) {
      _focusResultsForQuery = query;
    }
    super.handleSearchSubmit();
  }

  @override
  void refresh() {
    if (!mounted) return;
    runSearch(searchController.text.trim());
  }

  /// Cmd+R / Ctrl+R re-runs the query currently on screen; `runSearch` no-ops
  /// on an empty field.
  @override
  void manualRefresh() {
    _loadTitles(again: true);
    refresh();
  }

  /// On a phone the keyboard would cover what the page suggests, so it waits
  /// for a tap on the field, or a second one on the tab.
  void _focusField() {
    if (!mounted) return;
    if (PlatformDetector.isMobile(context) && DateTime.now().difference(_shownAt) < const Duration(milliseconds: 600)) {
      return;
    }
    searchFocusNode.requestFocus();
  }

  /// Focus the search input field
  @override
  void focusSearchInput() => _focusField();

  @override
  void focusActiveTabIfReady() => _focusField();

  /// Apply a complete query submitted from the Plezy companion remote: set the
  /// text, dismiss any open on-screen keyboard, land focus on the input without
  /// (re)opening the OSK, and run the search now — the first result takes focus
  /// when it lands (via onSearchCompleted). The user already typed the query on
  /// their phone, so the TV keyboard must never be up afterwards.
  @override
  void submitSearchQuery(String query) {
    if (!mounted) return;
    final trimmed = query.trim();
    searchController.text = trimmed; // listener arms the debounce / resets state

    // Focusing the field normally auto-opens the OSK; a remote search must not
    // show it, and must dismiss one the TV user already had open (the phone's
    // Search chip sends tabSearch before the query arrives).
    _tvTextInputController.closeTextInput();
    if (trimmed.isEmpty) return;

    // Land focus on the (visible) input immediately so the D-pad remote is
    // never stranded on the hidden previous tab — while the search is in
    // flight, when it fails, and when it returns nothing.
    _tvTextInputController.focusInputWithoutOpening();

    // Same path as the OSK Search key: jumps straight to already-matching
    // results, or cancels the debounce and runs now; the screen override arms
    // _focusResultsForQuery so results take focus when they land.
    handleSearchSubmit();
  }

  /// Searches for [words] as if they had been typed.
  void _say(String words) {
    if (PlatformDetector.isTV() || InputModeTracker.isKeyboardMode(context, listen: false)) {
      submitSearchQuery(words);
      return;
    }
    if (PlatformDetector.isMobile(context)) FocusManager.instance.primaryFocus?.unfocus();
    searchController.value = TextEditingValue(
      text: words,
      selection: TextSelection.collapsed(offset: words.length),
    );
    if (words.trim() != lastSearchedQuery) unawaited(runSearch(words.trim()));
  }

  // Public method to fully reload all content (for profile switches)
  @override
  void fullRefresh() {
    if (!mounted) return;
    appLogger.d('SearchScreen.fullRefresh() called - clearing search and reloading');
    // Clearing the field resets the search state through the text listener.
    _focusResultsForQuery = null;
    searchController.clear();
    _catalog.forget();
    setState(() {
      _popular = const [];
      _ideas = const [];
      _wanted = const [];
    });
    _loadTitles();
    unawaited(_loadWanted());
  }

  Future<void> updateItem(MediaItem source) async {
    if (!mounted) return;
    final serverId = source.serverId;
    if (serverId == null) return;

    try {
      final multiServer = context.read<MultiServerProvider>();
      final updated = await multiServer.getClientForServer(ServerId(serverId))?.fetchItem(source.id);
      if (!mounted || updated == null) return;
      // A fresh Jellyfin `fetchItem` carries no library field, and a
      // library-less row would lose its label (#1970); keep the identity
      // and library context the search stamped on the original row.
      final merged = mergeFetchedMediaItem(fetched: updated, fallbackServerId: ServerId(serverId), existing: source);
      setState(() => _renewed[source.globalKey] = merged);
    } catch (e) {
      appLogger.d('Search item refresh skipped for ${source.globalKey}', error: e);
    }
  }

  // Where a tap leads

  /// Keeps what the search led to. A wish is worth more than the one title
  /// that was picked from what it found.
  void _remember(RecentSearch found) {
    if (_typed.isEmpty) return;
    context.read<RecentSearches?>()?.add(_answer.wish == null ? found : RecentSearch.words(_typed));
  }

  Future<void> _open(MediaItem item, {bool play = false}) async {
    _remember(RecentSearches.canKeep(item) ? RecentSearch.title(item) : RecentSearch.words(_typed));
    final result = await navigateToMediaItem(
      context,
      _fresh(item),
      playDirectly: play,
      onRefresh: (item) => unawaited(updateItem(item)),
    );
    if (!mounted) return;
    switch (result) {
      case MediaNavigationResult.unsupported:
        showAppSnackBar(context, t.messages.musicNotSupported);
      case MediaNavigationResult.listRefreshNeeded:
        _loadTitles(again: true);
        refresh();
      case MediaNavigationResult.navigated || MediaNavigationResult.librarySelected:
        break;
    }
  }

  void _openPerson(MediaPerson person) {
    _remember(RecentSearch.person(person));
    unawaited(
      navigateToPersonMedia(
        context,
        personId: person.id,
        name: person.name,
        thumbPath: person.thumbPath,
        serverId: person.serverId,
        serverName: person.serverName,
        backend: person.backend,
      ),
    );
  }

  void _openRecent(RecentSearch search) {
    final title = search.titleId == null ? null : _catalog.index?[search.titleId!]?.item;
    final client = _anyClient;
    if (title != null) {
      unawaited(_open(title));
    } else if (search.personId case final person? when client != null) {
      unawaited(
        navigateToPersonMedia(
          context,
          personId: person,
          name: search.text,
          thumbPath: search.picture,
          serverId: client.serverId,
          serverName: client.serverName,
          backend: client.backend,
        ),
      );
    } else {
      _say(search.text);
    }
  }

  MediaServerClient? get _anyClient =>
      context.read<MultiServerProvider?>()?.serverManager.visibleOnlineClients.values.firstOrNull;

  MediaServerClient? _clientFor(MediaItem item) => context.tryGetMediaClientForServer(serverIdOrNull(item.serverId));

  void _navigateToSidebar() {
    MainScreenFocusScope.focusSidebarOf(context);
  }

  // The picture behind the page

  void _updateScene() {
    final item = _typed.isEmpty
        ? (_popular.isEmpty ? null : _popular[math.min(_popularTurns.index.value, _popular.length - 1)].item)
        : _answer.scene;
    // Posters that follow at once have the page to themselves further down.
    final wanted = item == null ? null : (item: item, low: _typed.isNotEmpty && _answer.best == null);
    _sceneTimer?.cancel();
    if (wanted?.item.globalKey == _scene.value?.item.globalKey && wanted?.low == _scene.value?.low) return;
    // While an answer is on its way the picture stays.
    if (_typed.isNotEmpty && wanted == null && !_settled) return;
    void show() {
      _scene.value = wanted;
      if (_answer.best case final best? when best.summary == null) unawaited(updateItem(best));
    }

    if (_typed.isEmpty || _scene.value == null && wanted == null) {
      show();
    } else {
      _sceneTimer = Timer(_sceneDelay, show);
    }
  }

  void _updateTurns() {
    if (!mounted) return;
    _popularTurns.update(
      count: _popular.length,
      running: _shown && _typed.isEmpty && !_popularHeld && !MediaQuery.disableAnimationsOf(context),
    );
  }

  void _onPopularLit(int place, bool lit) {
    _popularHeld = lit;
    if (lit) _popularTurns.show(place);
    _updateTurns();
  }

  // Filters

  /// Chip display order. `folder`/`unknown` are never search kinds, and
  /// `clip`/`photo` rows (Plex extras, Jellyfin/Emby home and music videos)
  /// stay reachable under "All" without a chip of their own.
  static const List<MediaKind> _kindFilterOrder = [
    MediaKind.movie,
    MediaKind.show,
    MediaKind.season,
    MediaKind.episode,
    MediaKind.artist,
    MediaKind.album,
    MediaKind.track,
    MediaKind.collection,
    MediaKind.playlist,
  ];

  static List<MediaKind> _kindsIn(List<MediaItem> items) {
    if (items.isEmpty) return const [];
    final present = {for (final item in items) item.kind};
    return [
      for (final kind in _kindFilterOrder)
        if (present.contains(kind)) kind,
    ];
  }

  List<MediaPerson> get _people => [?_answer.person, ..._answer.people];

  /// Chip order: All, the media kinds present, then People.
  List<_SearchFilter> get _filterOptions => [
    const _AllResults(),
    for (final kind in _candidateKinds) _KindResults(kind),
    if (_people.isNotEmpty) const _PeopleResults(),
  ];

  /// "All" plus a single other option (one kind, or only people) has nothing
  /// to filter. A wish says itself which kinds it is about.
  bool get _showFilterChips => _answer.wish == null && _candidateKinds.length + (_people.isEmpty ? 0 : 1) > 1;

  bool _hasCandidatesFor(_SearchFilter filter) => switch (filter) {
    _AllResults() => true,
    _KindResults(:final kind) => _candidateKinds.contains(kind),
    _PeopleResults() => _people.isNotEmpty,
  };

  void _selectFilter(_SearchFilter filter) {
    if (filter == _selectedFilter) return;
    setState(() => _selectedFilter = filter);
  }

  void _resetFilter() {
    _selectedFilter = const _AllResults();
    _candidateKinds = const [];
  }

  FocusNode _chipFocusNode(_SearchFilter filter) => switch (filter) {
    _AllResults() => _allChipFocusNode,
    _KindResults(:final kind) => _kindChipFocusNodes.putIfAbsent(
      kind,
      () => FocusNode(debugLabel: 'SearchKindChip_${kind.id}'),
    ),
    _PeopleResults() => _peopleChipFocusNode,
  };

  /// D-pad landing point for the chip row: the chip that is currently active.
  void _focusFilterChips() => _chipFocusNode(_selectedFilter).requestFocus();

  void _focusAboveResults() => _showFilterChips ? _focusFilterChips() : searchFocusNode.requestFocus();

  VoidCallback? get _belowField {
    if (_typed.isEmpty) {
      final hasStart = _popular.isNotEmpty || (context.read<RecentSearches?>()?.entries.isNotEmpty ?? false);
      return hasStart ? firstResultFocusNode.requestFocus : null;
    }
    if (_answer.isEmpty && _elsewhere.isEmpty) {
      return _settled && !lastSearchFailed && _ideas.isNotEmpty ? firstResultFocusNode.requestFocus : null;
    }
    return _showFilterChips ? _focusFilterChips : firstResultFocusNode.requestFocus;
  }

  String _filterLabel(_SearchFilter filter) => switch (filter) {
    _AllResults() => t.libraries.groupings.all,
    _KindResults(:final kind) => _kindFilterLabel(kind),
    _PeopleResults() => t.search.people,
  };

  String _kindFilterLabel(MediaKind kind) => switch (kind) {
    MediaKind.movie => t.libraries.groupings.movies,
    MediaKind.show => t.libraries.groupings.shows,
    MediaKind.season => t.libraries.groupings.seasons,
    MediaKind.episode => t.libraries.groupings.episodes,
    MediaKind.artist => t.libraries.groupings.artists,
    MediaKind.album => t.libraries.groupings.albums,
    MediaKind.track => t.libraries.groupings.tracks,
    MediaKind.collection => t.libraries.tabs.collections,
    MediaKind.playlist => t.libraries.tabs.playlists,
    // Unreachable: excluded from _kindFilterOrder.
    MediaKind.clip || MediaKind.photo || MediaKind.folder || MediaKind.unknown => kind.id,
  };

  Widget _buildFilterChips() {
    // Chips trap RIGHT to keep focus inside the strip (see
    // FocusableChipStateMixin), so left/right neighbors are wired explicitly,
    // like every other tab-chip strip.
    final filters = _filterOptions;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: PlatformDetector.pageGutter(context)),
      child: TabChipStrip(
        children: [
          for (final (index, filter) in filters.indexed) ...[
            if (index > 0) const SizedBox(width: 8),
            FocusableTabChip(
              label: _filterLabel(filter),
              isSelected: _selectedFilter == filter,
              focusNode: _chipFocusNode(filter),
              onSelect: () => _selectFilter(filter),
              onNavigateLeft: index == 0 ? _navigateToSidebar : () => _chipFocusNode(filters[index - 1]).requestFocus(),
              onNavigateRight: index < filters.length - 1
                  ? () => _chipFocusNode(filters[index + 1]).requestFocus()
                  : null,
              onNavigateUp: searchFocusNode.requestFocus,
              onNavigateDown: firstResultFocusNode.requestFocus,
              onBack: _navigateToSidebar,
            ),
          ],
        ],
      ),
    );
  }

  // The page

  SearchActions get _actions => SearchActions(
    clientFor: _clientFor,
    clientOf: (person) => context.tryGetMediaClientForServer(person.serverId),
    onOpen: (item) => unawaited(_open(item)),
    onPlay: (item) => unawaited(_open(item, play: true)),
    onPerson: _openPerson,
    onTakeOut: (part) {
      final wish = _answer.wish;
      final words = wish?.parts.where((words) => identical(words.part, part)).firstOrNull;
      if (words != null) _say(wish!.without(words));
    },
    onViewAll: (kind) {
      _selectFilter(kind == null ? const _PeopleResults() : _KindResults(kind));
      _scroll.jumpTo(0);
    },
    onRefresh: updateItem,
    onListRefresh: refresh,
    toSidebar: _navigateToSidebar,
    up: _focusAboveResults,
  );

  Widget _buildStart(BuildContext context, {required bool wide}) {
    final recent = context.watch<RecentSearches?>();
    return SearchStart(
      wide: wide,
      index: _catalog.index,
      recent: recent?.entries ?? const [],
      popular: _popular,
      trending: _trending,
      ideas: _ideas,
      wanted: _wanted,
      lit: _popularTurns.index,
      clientFor: _clientFor,
      anyClient: _anyClient,
      onRecent: _openRecent,
      onForget: (search) => recent?.remove(search),
      onForgetAll: () => recent?.clear(),
      onTitle: (item) => unawaited(_open(item)),
      onIdea: (idea) => _say(idea.text),
      onLit: _onPopularLit,
      firstFocus: firstResultFocusNode,
      onNavigateUp: searchFocusNode.requestFocus,
      onNavigateLeft: _navigateToSidebar,
    );
  }

  List<Widget> _buildResults(BuildContext context, {required bool wide}) {
    if (_answer.isEmpty && _elsewhere.isEmpty) {
      if (isSearching) return [LoadingIndicatorBox.sliver];
      if (!_settled) return const [];
      // Nothing by that name is no reason to stop looking.
      if (!lastSearchFailed && _ideas.isNotEmpty) {
        return [
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(PlatformDetector.pageGutter(context), wide ? 28 : 8, 16, wide ? 44 : 28),
              child: Text(
                t.messages.noResultsFound,
                style: TextStyle(
                  color: tokens(context).text,
                  fontSize: wide ? 34 : 26,
                  height: 1.2,
                  fontWeight: FontWeight.w800,
                  letterSpacing: wide ? -1 : -0.6,
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SearchIdeasSection(
              ideas: _ideas,
              clientFor: _clientFor,
              onIdea: (idea) => _say(idea.text),
              firstFocus: firstResultFocusNode,
              onNavigateUp: searchFocusNode.requestFocus,
              onNavigateLeft: _navigateToSidebar,
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 40)),
        ];
      }
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: lastSearchFailed
              ? StateMessageWidget(message: t.explore.searchFailed, icon: Symbols.error_rounded, iconSize: 80)
              : StateMessageWidget(
                  message: t.messages.noResultsFound,
                  subtitle: t.search.tryDifferentTerm,
                  icon: Symbols.search_off_rounded,
                  iconSize: 80,
                ),
        ),
      ];
    }
    final showServerName = context.select<MultiServerProvider, bool>((servers) => servers.totalServerCount > 1);
    final padding = EdgeInsets.symmetric(horizontal: PlatformDetector.pageGutter(context));
    return [
      // Its room is there from the first letter: the server's part of the
      // answer must not push the rest down.
      SliverToBoxAdapter(
        child: SizedBox(
          height: _showFilterChips || wide && _answer.wish == null ? 56 : 0,
          child: _showFilterChips ? Align(alignment: Alignment.topLeft, child: _buildFilterChips()) : null,
        ),
      ),
      switch (_selectedFilter) {
        _AllResults() => SearchAnswerSliver(
          answer: _renewed.isEmpty ? _answer : _answer.map(_fresh),
          story: _story,
          elsewhere: _elsewhere,
          wide: wide,
          actions: _actions,
          firstFocus: firstResultFocusNode,
          showServerName: showServerName,
        ),
        _KindResults(:final kind) when kind == MediaKind.movie || kind == MediaKind.show => SearchPosters(
          items: _ofKind(kind),
          actions: _actions,
          padding: padding,
          firstFocus: firstResultFocusNode,
        ),
        _KindResults(:final kind) => SearchRows(
          items: _ofKind(kind),
          actions: _actions,
          firstFocus: firstResultFocusNode,
          showServerName: showServerName,
        ),
        _PeopleResults() => SearchPeople(
          people: _people,
          actions: _actions,
          firstFocus: firstResultFocusNode,
          showServerName: showServerName,
        ),
      },
    ];
  }

  List<MediaItem> _ofKind(MediaKind kind) => [
    for (final item in _answer.items)
      if (item.kind == kind) _fresh(item),
  ];

  @override
  Widget build(BuildContext context) {
    final topNavigation = PlatformDetector.usesTopNavigation(context);
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 900 && !PlatformDetector.isPhone(context);
    final typed = _typed.isNotEmpty;
    return Scaffold(
      backgroundColor: topNavigation ? Colors.transparent : null,
      body: Stack(
        children: [
          if (wide) _SearchScene(scene: _scene, scroll: _scroll, clientFor: _clientFor, active: _shown),
          SafeArea(
            // The page passes behind the top bar, like the ones with a picture.
            top: !topNavigation,
            child: CustomScrollView(
              controller: _scroll,
              primary: false,
              slivers: [
                // The top bar already names the page.
                if (topNavigation)
                  SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).top + 28))
                else
                  DesktopSliverAppBar(title: Text(t.common.search), floating: true),
                SliverToBoxAdapter(
                  child: SearchInputField(
                    controller: searchController,
                    focusNode: searchFocusNode,
                    debugLabel: searchDebugLabel,
                    hintText: t.search.hint,
                    large: wide,
                    busy: typed && !_settled && !_answer.isEmpty,
                    examples: PlatformDetector.isTV()
                        ? const []
                        : [for (final idea in _ideas) t.search.tryIt(idea: idea.text)],
                    tvTextInputController: _tvTextInputController,
                    onNavigateLeft: _navigateToSidebar,
                    onNavigateDown: _belowField,
                    onEditingComplete: PlatformDetector.isTV() ? handleSearchSubmit : null,
                    onBack: () {
                      if (searchController.text.isNotEmpty) {
                        searchController.clear();
                      } else {
                        _navigateToSidebar();
                      }
                    },
                  ),
                ),
                if (typed)
                  ..._buildResults(context, wide: wide)
                else
                  SliverToBoxAdapter(child: _buildStart(context, wide: wide)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The picture that lights the page from behind. It leaves with the scrolling.
class _SearchScene extends StatelessWidget {
  const _SearchScene({required this.scene, required this.scroll, required this.clientFor, required this.active});

  final ValueNotifier<_Scene?> scene;
  final ScrollController scroll;
  final MediaServerClient? Function(MediaItem item) clientFor;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final height = math.min(size.height * 0.86, size.width * 0.5).floorToDouble();
    final lowHeight = (height * 0.62).floorToDouble();
    final bg = tokens(context).bg;
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      height: height,
      child: IgnorePointer(
        child: ListenableBuilder(
          listenable: scroll,
          builder: (context, child) {
            final gone = scroll.hasClients ? math.max(0.0, scroll.offset) : 0.0;
            return Transform.translate(
              offset: Offset(0, -gone * 0.6),
              child: Opacity(opacity: (1 - gone / (height * 0.7)).clamp(0, 1), child: child),
            );
          },
          child: ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                ValueListenableBuilder<_Scene?>(
                  valueListenable: scene,
                  builder: (context, scene, _) => AnimatedSwitcher(
                    duration: const Duration(milliseconds: 700),
                    child: switch (scene) {
                      null => const SizedBox.expand(),
                      (:final item, :final low) => Align(
                        key: ValueKey(low),
                        alignment: Alignment.topCenter,
                        child: SizedBox(
                          height: low ? lowHeight : height,
                          child: StageArtwork(
                            item: item,
                            client: clientFor(item),
                            width: size.width,
                            height: low ? lowHeight : height,
                            active: active,
                          ),
                        ),
                      ),
                    },
                  ),
                ),
                // Behind the field, which reaches over the bright side too.
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [bg.withValues(alpha: 0.62), bg.withValues(alpha: 0.5), bg.withValues(alpha: 0)],
                      stops: const [0, 0.22, 0.5],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A title whose picture lights the page; [low] when only the top of it.
typedef _Scene = ({MediaItem item, bool low});

final class _SearchUnavailableException implements Exception {
  const _SearchUnavailableException();
}

/// One chip of the search results filter strip.
sealed class _SearchFilter {
  const _SearchFilter();
}

final class _AllResults extends _SearchFilter {
  const _AllResults();
}

final class _KindResults extends _SearchFilter {
  final MediaKind kind;

  const _KindResults(this.kind);

  @override
  bool operator ==(Object other) => other is _KindResults && other.kind == kind;

  @override
  int get hashCode => kind.hashCode;
}

final class _PeopleResults extends _SearchFilter {
  const _PeopleResults();
}
