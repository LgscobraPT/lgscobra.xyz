import 'dart:async';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../alerts/episode_alerts.dart';
import '../alerts/episode_watcher.dart';
import '../badges/badge_case.dart';
import '../badges/badge_notice.dart';
import '../badges/badge_watcher.dart';
import '../connection/connection_registry.dart';
import '../focus/covered_route_focus_boundary.dart';
import '../focus/key_event_utils.dart';
import '../handoff/handoff_desk.dart';
import '../handoff/handoff_notice.dart';
import '../handoff/playing_here.dart';
import '../media/ids.dart';
import '../media/media_server_client.dart';
import '../people/people_board.dart';
import '../people/public_profile_teller.dart';
import '../profiles/active_profile_provider.dart';
import '../profiles/plex_home_service.dart';
import '../profiles/profile_connection_registry.dart';
import '../profiles/profile_selection_policy.dart';
import '../intros/intro_habits.dart';
import '../profiles/series_paces.dart';
import '../providers/catalog_sources_provider.dart';
import '../providers/companion_remote_provider.dart';
import '../providers/discover_provider.dart';
import '../providers/download_provider.dart';
import '../providers/explore_provider.dart';
import '../providers/hidden_libraries_provider.dart';
import '../providers/libraries_provider.dart';
import '../providers/multi_server_provider.dart';
import '../providers/offline_mode_provider.dart';
import '../providers/playback_state_provider.dart';
import '../providers/seerr_account_provider.dart';
import '../providers/trackers_provider.dart';
import '../providers/watch_state_store.dart';
import '../database/app_database.dart';
import '../screens/main_screen.dart';
import '../screensaver/screensaver.dart';
import '../screens/video_player_screen.dart';
import '../search/recent_searches.dart';
import '../smart_downloads/download_shelf.dart';
import '../smart_downloads/smart_downloads.dart';
import '../smart_downloads/smart_downloads_keeper.dart';
import '../services/jellyfin_client.dart';
import '../services/api_cache.dart';
import '../services/agent_control_service.dart';
import '../services/catalog/catalog_library_matcher.dart';
import '../services/music/music_playback_service.dart';
import '../services/music/music_playback_service_impl.dart';
import '../services/music/music_session_store.dart';
import '../services/offline_watch_sync_service.dart';
import '../services/settings_service.dart';
import '../services/storage_service.dart';
import '../services/system_shelf_service.dart';
import '../tracks/track_habits.dart';
import '../utils/app_logger.dart';
import '../watch_together/providers/watch_together_provider.dart';
import '../watch_together/watch_together.dart' show WatchNoticeListener;
import '../watchlist/library_titles.dart';
import '../calendar/release_calendar.dart';
import '../watchlist/missing_seasons.dart';
import '../watchlist/own_list_source.dart';
import '../watchlist/request_desk.dart';
import '../watchlist/watchlist.dart';
import '../widgets/music/mini_player.dart';
import '../widgets/agent_control_scope.dart';
import 'profile_navigation_scope.dart';
import 'settings_shortcut.dart';

CatalogSourcesProvider _createCatalogSourcesProvider(BuildContext context) {
  return CatalogSourcesProvider(
    plexSessionSupplier: () => resolvePlexDiscoverSession(
      activeProfile: context.read<ActiveProfileProvider>(),
      connections: context.read<ConnectionRegistry>(),
      profileConnections: context.read<ProfileConnectionRegistry>(),
    ),
    ownList: OwnListSource(context.read<Watchlist>()),
  );
}

/// The active profile's server. There is one: the app is built for it.
JellyfinClient? _jellyfinOf(MultiServerProvider servers) =>
    servers.serverManager.visibleOnlineClients.values.whereType<JellyfinClient>().firstOrNull;

/// Root route for an active profile session.
///
/// The root app navigator owns setup/auth/profile-picking. This route owns the
/// profile-scoped provider tree and a nested navigator for all content routes.
/// Changing the active profile changes the keyed boundary below, disposing the
/// old nested navigator, MainScreen, tab state, and profile-scoped providers.
///
/// Keep profile-owned routes, dialogs, sheets, and virtual keyboards on the
/// nearest navigator from this subtree. Keep setup/auth/PIN/profile-picker flows
/// on the root navigator so they survive this subtree being replaced. While one
/// of those covers this route, [CoveredRouteFocusBoundary] keeps the subtree
/// from taking focus: nested routes still read as current, so their focus
/// self-heals would otherwise pull the remote behind the covering route.
class ProfileSessionScreen extends StatefulWidget {
  const ProfileSessionScreen({super.key, this.isOfflineMode = false, this.initialPromptHandled = false})
    : profileShellBuilder = null,
      trackerHttpClientFactory = null;

  @visibleForTesting
  const ProfileSessionScreen.forTesting({
    super.key,
    this.isOfflineMode = false,
    this.initialPromptHandled = false,
    required this.profileShellBuilder,
    required http.Client Function() httpClientFactory,
  }) : trackerHttpClientFactory = httpClientFactory;

  final bool isOfflineMode;
  final bool initialPromptHandled;
  final WidgetBuilder? profileShellBuilder;
  final http.Client Function()? trackerHttpClientFactory;

  @override
  State<ProfileSessionScreen> createState() => _ProfileSessionScreenState();
}

class _ProfileSessionScreenState extends State<ProfileSessionScreen> {
  // Profile changes remount the inner session, but the root route survives.
  // Treat the initial launch/profile prompt as handled after the first session
  // frame so switching profiles from the root picker does not immediately open
  // another required-selection picker underneath it. Flipped via a post-frame
  // callback rather than during build to avoid mutating state mid-build.
  bool _hasBuiltSession = false;

  bool _seenFirstActiveId = false;
  String? _lastSessionActiveId;

  final SystemShelfService _shelf = SystemShelfService();
  bool Function(String profileId)? _shelfPolicy;
  ActiveProfileProvider? _shelfPolicyProfiles;
  ValueNotifier<bool>? _shelfPolicySelectionOnOpen;

  @override
  void initState() {
    super.initState();
    _installShelfPolicy();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _hasBuiltSession = true;
    });
  }

  @override
  void dispose() {
    _shelfPolicyProfiles?.removeListener(_shelf.refreshPublicationPolicy);
    _shelfPolicySelectionOnOpen?.removeListener(_shelf.refreshPublicationPolicy);
    if (identical(_shelf.publicationPolicy, _shelfPolicy)) _shelf.publicationPolicy = null;
    super.dispose();
  }

  /// Keeps a PIN-gated profile off the launcher shelf
  /// ([ProfileSelectionPolicy.mayPublishToSystemShelf]), re-applied whenever
  /// the profiles (PINs, count) or the ask-on-open setting change.
  void _installShelfPolicy() {
    final settings = SettingsService.instanceOrNull;
    if (settings == null) return;
    final activeProfile = context.read<ActiveProfileProvider>();
    bool policy(String profileId) => activeProfile.mayPublishToSystemShelf(profileId, settings);
    _shelfPolicy = policy;
    _shelf.publicationPolicy = policy;
    _shelfPolicyProfiles = activeProfile..addListener(_shelf.refreshPublicationPolicy);
    _shelfPolicySelectionOnOpen = settings.listenable(SettingsService.requireProfileSelectionOnOpen)
      ..addListener(_shelf.refreshPublicationPolicy);
    _shelf.refreshPublicationPolicy();
  }

  /// The keyed remount below recreates every session-scoped provider on a
  /// profile switch, but [ApiCache] is app-global and its Plex rows are
  /// keyed by server only — one home user's cached responses would serve
  /// the next user's session. Clear the volatile rows at the seam itself;
  /// doing it from inside MainScreen can't work, the remount unmounts it
  /// before any settle-await completes.
  void _onSessionProfileChanged(String? activeId) {
    final shelf = _shelf;
    if (!_seenFirstActiveId) {
      _seenFirstActiveId = true;
      _lastSessionActiveId = activeId;
      if (activeId != null) shelf.beginProfileSession(activeId);
      return;
    }
    final oldOwner = _lastSessionActiveId;
    if (oldOwner == activeId) return;
    if (oldOwner != null) {
      // endProfileSession invalidates synchronously and queues its clear before
      // the new owner is admitted below.
      unawaited(shelf.endProfileSession(oldOwner));
    }
    _lastSessionActiveId = activeId;
    if (activeId != null) shelf.beginProfileSession(activeId);
    unawaited(ApiCache.clearRegisteredVolatile());
  }

  @override
  Widget build(BuildContext context) {
    return Selector<ActiveProfileProvider, String?>(
      selector: (_, activeProfile) => activeProfile.activeId,
      builder: (context, activeId, _) {
        _onSessionProfileChanged(activeId);
        final initialPromptHandled = widget.initialPromptHandled || _hasBuiltSession;
        return KeyedSubtree(
          key: ValueKey<String?>('profile-session:$activeId'),
          child: MultiProvider(
            providers: [
              ChangeNotifierProxyProvider<MultiServerProvider, WatchStateStore>(
                create: (_) => WatchStateStore(),
                update: (_, multiServer, previous) {
                  final provider = previous ?? WatchStateStore();
                  provider.setActiveProfileId(activeId);
                  provider.setActiveClientScopesByServer({
                    for (final serverId in multiServer.serverManager.serverIds)
                      serverId: multiServer.serverManager.getClient(ServerId(serverId))?.cacheServerId,
                  });
                  return provider;
                },
              ),
              ChangeNotifierProvider(
                create: (context) {
                  final provider = TrackersProvider(httpClientFactory: widget.trackerHttpClientFactory);
                  unawaited(
                    provider.onActiveProfileChanged(activeId).catchError((Object e, StackTrace s) {
                      appLogger.w('Trackers profile hydrate failed', error: e, stackTrace: s);
                    }),
                  );
                  return provider;
                },
              ),
              ChangeNotifierProvider(
                create: (context) {
                  final provider = SeerrAccountProvider();
                  provider.bindPlexTokenSupplier(
                    buildSeerrPlexTokenSupplier(
                      activeProfile: context.read<ActiveProfileProvider>(),
                      connections: context.read<ConnectionRegistry>(),
                      profileConnections: context.read<ProfileConnectionRegistry>(),
                    ),
                  );
                  unawaited(
                    provider.onActiveProfileChanged(activeId).catchError((Object e, StackTrace s) {
                      appLogger.w('Seerr profile hydrate failed', error: e, stackTrace: s);
                    }),
                  );
                  return provider;
                },
              ),
              ChangeNotifierProvider(
                create: (context) {
                  final servers = context.read<MultiServerProvider>();
                  return Watchlist(
                    profileId: activeId ?? '',
                    prefs: context.read<StorageService>().prefs,
                    store: () => _jellyfinOf(servers),
                  );
                },
              ),
              ChangeNotifierProvider(
                create: (context) {
                  final servers = context.read<MultiServerProvider>();
                  return SeriesPaces(
                    profileId: activeId ?? '',
                    prefs: context.read<StorageService>().prefs,
                    store: () => _jellyfinOf(servers),
                  );
                },
              ),
              Provider(
                create: (context) {
                  final servers = context.read<MultiServerProvider>();
                  return IntroHabits(
                    profileId: activeId ?? '',
                    prefs: context.read<StorageService>().prefs,
                    store: () => _jellyfinOf(servers),
                  );
                },
                dispose: (_, habits) => habits.dispose(),
              ),
              ChangeNotifierProvider(
                create: (context) {
                  final servers = context.read<MultiServerProvider>();
                  return TrackHabits(
                    profileId: activeId ?? '',
                    prefs: context.read<StorageService>().prefs,
                    store: () => _jellyfinOf(servers),
                    isOn: () {
                      final settings = SettingsService.instance;
                      return settings.read(SettingsService.learnTrackHabits) &&
                          settings.read(SettingsService.rememberTrackSelections) &&
                          !settings.read(SettingsService.followServerTrackSelections);
                    },
                  );
                },
              ),
              ChangeNotifierProvider(
                // Tells the server which profile is open, whatever page shows.
                lazy: false,
                create: (context) {
                  final servers = context.read<MultiServerProvider>();
                  return PeopleBoard(
                    profileId: activeId ?? '',
                    source: () => _jellyfinOf(servers),
                    store: () => _jellyfinOf(servers),
                  );
                },
              ),
              ChangeNotifierProvider(
                create: (context) {
                  final servers = context.read<MultiServerProvider>();
                  return BadgeCase(
                    profileId: activeId ?? '',
                    prefs: context.read<StorageService>().prefs,
                    store: () => _jellyfinOf(servers),
                  );
                },
              ),
              ChangeNotifierProvider(
                create: (context) {
                  final servers = context.read<MultiServerProvider>();
                  return HandoffDesk(
                    profileId: activeId ?? '',
                    prefs: context.read<StorageService>().prefs,
                    link: () => _jellyfinOf(servers),
                    playing: const VideoPlayingHere(),
                    isOn: () => SettingsService.instance.read(SettingsService.handoff),
                    deviceKind: deviceKindHere,
                  );
                },
              ),
              ChangeNotifierProvider(
                create: (context) =>
                    EpisodeAlerts(profileId: activeId ?? '', prefs: context.read<StorageService>().prefs),
              ),
              ChangeNotifierProvider(
                create: (context) {
                  final servers = context.read<MultiServerProvider>();
                  final network = context.read<OfflineModeProvider>();
                  return SmartDownloads(
                    profileId: activeId ?? '',
                    prefs: context.read<StorageService>().prefs,
                    shelf: DownloadShelf(
                      profileId: activeId ?? '',
                      downloads: context.read<DownloadProvider>(),
                      client: () => _jellyfinOf(servers),
                    ),
                    source: () => _jellyfinOf(servers),
                    line: () => switch (network) {
                      OfflineModeProvider(hasNetworkConnection: false) => SmartLine.none,
                      OfflineModeProvider(isCellularOnly: true) => SmartLine.mobile,
                      _ => SmartLine.wifi,
                    },
                    isWatching: () => VideoPlayerScreenState.activeGlobalKey != null,
                  );
                },
              ),
              ChangeNotifierProvider(
                create: (context) =>
                    RecentSearches(profileId: activeId ?? '', prefs: context.read<StorageService>().prefs),
              ),
              ChangeNotifierProvider(
                create: (context) {
                  final servers = context.read<MultiServerProvider>();
                  return RequestDesk(
                    account: context.read<SeerrAccountProvider>(),
                    list: context.read<Watchlist>(),
                    jellyfin: () => _jellyfinOf(servers),
                  );
                },
              ),
              Provider(
                create: (context) {
                  final servers = context.read<MultiServerProvider>();
                  return ServerTitles(() => _jellyfinOf(servers));
                },
              ),
              ChangeNotifierProvider(
                create: (context) {
                  final servers = context.read<MultiServerProvider>();
                  return MissingSeasons(
                    desk: context.read<RequestDesk>(),
                    titles: context.read<ServerTitles>(),
                    server: () => _jellyfinOf(servers),
                    account: () => _jellyfinOf(servers)?.connection.id,
                  );
                },
              ),
              ChangeNotifierProvider(
                create: (context) {
                  final servers = context.read<MultiServerProvider>();
                  return ReleaseCalendar(
                    profileId: activeId ?? '',
                    list: context.read<Watchlist>(),
                    titles: context.read<ServerTitles>(),
                    server: () => _jellyfinOf(servers),
                  );
                },
              ),
              ChangeNotifierProxyProvider3<
                TrackersProvider,
                SeerrAccountProvider,
                ActiveProfileProvider,
                CatalogSourcesProvider
              >(
                create: (context) {
                  final provider = _createCatalogSourcesProvider(context);
                  unawaited(
                    provider.onActiveProfileChanged(activeId).catchError((Object e, StackTrace s) {
                      appLogger.w('Catalog sources profile hydrate failed', error: e, stackTrace: s);
                    }),
                  );
                  return provider;
                },
                update: (context, trackers, seerr, activeProfile, previous) {
                  final provider = previous ?? _createCatalogSourcesProvider(context);
                  provider.update(trackers, seerr);
                  unawaited(provider.onProfileBindingStateChanged(activeProfile.isBinding));
                  return provider;
                },
              ),
              ChangeNotifierProvider(
                create: (context) => ExploreProvider(context.read<CatalogSourcesProvider>()),
                lazy: true,
              ),
              Provider(
                create: (context) => CatalogLibraryMatcher(context.read<MultiServerProvider>()),
                dispose: (_, matcher) => matcher.dispose(),
                lazy: true,
              ),
              ChangeNotifierProvider(
                create: (context) =>
                    HiddenLibrariesProvider(storageService: context.read<StorageService>(), profileId: activeId),
                lazy: true,
              ),
              ChangeNotifierProvider(
                create: (context) {
                  final activeProfile = context.read<ActiveProfileProvider>();
                  return LibrariesProvider(
                    storageService: context.read<StorageService>(),
                    multiServer: context.read<MultiServerProvider>(),
                    isProfileBinding: () => activeProfile.isBinding,
                  );
                },
              ),
              ChangeNotifierProvider(
                create: (context) {
                  final activeProfile = context.read<ActiveProfileProvider>();
                  return DiscoverProvider(
                    context.read<MultiServerProvider>(),
                    context.read<HiddenLibrariesProvider>(),
                    context.read<LibrariesProvider>(),
                    // Created above in this same subtree, so its lifetime
                    // matches; the proxy reuses `previous`, so the reference
                    // stays valid for as long as this provider does.
                    watchStateStore: context.read<WatchStateStore>(),
                    isProfileBinding: () => activeProfile.isBinding,
                    // Defers push-triggered hub refetches while the player is
                    // up — same playback-quiet policy as the resume gate.
                    isRefreshBlocked: () => VideoPlayerScreenState.activeGlobalKey != null,
                    profileId: activeId,
                  );
                },
              ),
              ChangeNotifierProvider(create: (context) => PlaybackStateProvider()),
              // Profile-session scope so a profile switch tears the music
              // session down (dispose stops playback + releases the audio
              // core).
              ChangeNotifierProvider<MusicPlaybackService>(
                create: (context) => MusicPlaybackServiceImpl(
                  serverManager: context.read<MultiServerProvider>().serverManager,
                  database: context.read<AppDatabase>(),
                  offlineWatchService: context.read<OfflineWatchSyncService>(),
                  // Last-session restore (#2148) is per profile; no profile,
                  // nothing to restore.
                  sessionStore: activeId == null
                      ? null
                      : MusicSessionStore(database: context.read<AppDatabase>(), profileId: activeId),
                ),
              ),
              // Per profile: a profile switch disposes of it, which leaves the
              // room and closes the party.
              ChangeNotifierProvider(
                create: (context) {
                  final multiServer = context.read<MultiServerProvider>();
                  final activeProfile = context.read<ActiveProfileProvider>();
                  return WatchTogetherProvider(
                    clientFor: (serverId) => multiServer.getClientForServer(ServerId(serverId)),
                    findCopies: multiServer.aggregationService.findTitleCopiesAcrossServers,
                    displayName: () => activeProfile.active?.displayName ?? 'lgscobra.xyz',
                    profileId: () => activeProfile.activeId,
                    voteServer: () {
                      final client = multiServer.serverManager.visibleOnlineClients.values
                          .whereType<JellyfinClient>()
                          .firstOrNull;
                      return client == null ? null : (board: client, fetchItem: client.fetchItem);
                    },
                  );
                },
              ),
              ChangeNotifierProvider(
                create: (context) {
                  final provider = CompanionRemoteProvider();
                  // Keep a running host's crypto identity live: a home user
                  // removed or a borrowed connection revoked mid-session must
                  // stop controlling the broadcast.
                  provider.bindProfileServices(
                    connections: context.read<ConnectionRegistry>(),
                    activeProfile: context.read<ActiveProfileProvider>(),
                    profileConnections: context.read<ProfileConnectionRegistry>(),
                    plexHome: context.read<PlexHomeService>(),
                  );
                  return provider;
                },
              ),
            ],
            child: WatchNoticeListener(
              child: EpisodeWatcher(
                child: PublicProfileTeller(
                  child: BadgeWatcher(
                    child: SmartDownloadsKeeper(
                      child: CoveredRouteFocusBoundary(
                        child: _ProfileSessionNavigator(
                          isOfflineMode: widget.isOfflineMode,
                          initialPromptHandled: initialPromptHandled,
                          profileShellBuilder: widget.profileShellBuilder,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ProfileSessionNavigator extends StatefulWidget {
  const _ProfileSessionNavigator({
    required this.isOfflineMode,
    required this.initialPromptHandled,
    required this.profileShellBuilder,
  });

  final bool isOfflineMode;
  final bool initialPromptHandled;
  final WidgetBuilder? profileShellBuilder;

  @override
  State<_ProfileSessionNavigator> createState() => _ProfileSessionNavigatorState();
}

class _ProfileSessionNavigatorState extends State<_ProfileSessionNavigator> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _mainScaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();
  final _routeObserver = RouteObserver<PageRoute<dynamic>>();

  // Music mini-player wiring: the route observer hides the overlay while the
  // video player / now-playing screen is up; the inset controller lets
  // MainScreen report its bottom-bar height so the overlay floats above it.
  final _musicRouteObserver = MusicUiRouteObserver();
  final _miniPlayerInsets = MiniPlayerInsetController();
  final _settingsRouteTracker = SettingsRouteTracker();

  @override
  void initState() {
    super.initState();
    profileNavigationRegistry.attachNavigator(_navigatorKey);
    profileNavigationRegistry.attachMainScaffoldMessenger(_mainScaffoldMessengerKey);
  }

  @override
  void dispose() {
    profileNavigationRegistry.detachNavigator(_navigatorKey);
    profileNavigationRegistry.detachMainScaffoldMessenger(_mainScaffoldMessengerKey);
    _miniPlayerInsets.dispose();
    _musicRouteObserver.suppress.dispose();
    super.dispose();
  }

  Widget _withAgentControls(Widget child) {
    if (!agentControlEnabled) return child;
    return AgentControlScope(
      profile: true,
      commandContext: () => _navigatorKey.currentState?.overlay?.context,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ProfileNavigationScope(
      navigatorKey: _navigatorKey,
      routeObserver: _routeObserver,
      mainScaffoldMessengerKey: _mainScaffoldMessengerKey,
      child: _withAgentControls(
        PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop || Screensaver.wake()) return;
            unawaited(_navigatorKey.currentState?.maybePop());
          },
          child: MultiProvider(
            providers: [
              ChangeNotifierProvider<MiniPlayerInsetController>.value(value: _miniPlayerInsets),
              Provider<MusicUiRouteObserver>.value(value: _musicRouteObserver),
            ],
            // The mini-player mounts ABOVE the nested navigator so it persists
            // across content routes (but inside the profile provider scope so
            // it dies with the session). SettingsShortcut wraps both so the
            // desktop open-settings chord also works with mini-player focus.
            child: SettingsShortcut(
              navigatorKey: _navigatorKey,
              settingsRoutes: _settingsRouteTracker,
              child: Screensaver(
                navigator: _navigatorKey,
                child: Stack(
                  children: [
                    Navigator(
                      key: _navigatorKey,
                      observers: [
                        _routeObserver,
                        _musicRouteObserver,
                        _settingsRouteTracker,
                        BackKeySuppressorObserver(),
                      ],
                      onGenerateRoute: _onGenerateRoute,
                    ),
                    const Positioned.fill(child: MusicMiniPlayerOverlay()),
                    Positioned.fill(child: HandoffNotice(navigator: _navigatorKey)),
                    Positioned.fill(child: BadgeNotice(navigator: _navigatorKey)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Route<dynamic> _onGenerateRoute(RouteSettings settings) {
    // This navigator's initial route is the profile shell. Content routes are
    // pushed imperatively from inside the shell, so named routes belong to the
    // root navigator unless this method is expanded intentionally.
    final routeName = settings.name;
    if (routeName != null && routeName != Navigator.defaultRouteName) {
      throw FlutterError('ProfileSessionNavigator does not handle named route "$routeName".');
    }

    return MaterialPageRoute<void>(
      settings: settings,
      builder: (context) =>
          widget.profileShellBuilder?.call(context) ??
          MainScreen(isOfflineMode: widget.isOfflineMode, initialPromptHandled: widget.initialPromptHandled),
    );
  }
}
