import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../focus/key_event_utils.dart';
import '../i18n/strings.g.dart';
import '../media/media_item.dart';
import '../media/media_server_client.dart';
import '../providers/multi_server_provider.dart';
import '../screens/video_player_screen.dart';
import '../services/jellyfin_client.dart';
import '../services/settings_service.dart';
import '../utils/app_logger.dart';
import '../utils/platform_detector.dart';
import '../utils/snackbar_helper.dart';
import '../utils/video_player_navigation.dart';
import '../utils/watch_state_notifier.dart';
import '../watch_together/providers/watch_together_provider.dart';
import '../widgets/music/mini_player.dart';
import '../widgets/overlay_sheet.dart';
import 'handoff_card.dart';
import 'handoff_desk.dart';
import 'playing_here.dart';

/// Asks where the profile's other devices are when the app opens and each time
/// it comes to the front, and shows the title to go on with.
///
/// Mount it over the profile's navigator.
class HandoffNotice extends StatefulWidget {
  const HandoffNotice({super.key, required this.navigator});

  final GlobalKey<NavigatorState> navigator;

  @override
  State<HandoffNotice> createState() => _HandoffNoticeState();
}

class _HandoffNoticeState extends State<HandoffNotice> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _stays = Duration(seconds: 30);

  /// It only says where the film went.
  static const _staysAfterLeaving = Duration(seconds: 12);
  static const _again = Duration(seconds: 2);

  /// On a computer the app comes to the front with every click on its window.
  static const _betweenLooks = Duration(seconds: 5);

  late final _shown = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
    reverseDuration: const Duration(milliseconds: 220),
  );
  final _scope = FocusScopeNode(debugLabel: 'handoff_card');
  late final MultiServerProvider _servers = context.read<MultiServerProvider>();
  late final ValueNotifier<bool>? _enabled = SettingsService.instanceOrNull?.listenable(SettingsService.handoff);
  HandoffDesk? _desk;

  /// What the card shows, also while it leaves.
  ({HandoffOffer offer, MediaItem item})? _card;
  Timer? _timer;
  Timer? _lookAgain;
  DateTime? _lookedAt;
  FocusNode? _focusedBefore;
  bool _hovered = false;
  bool _taking = false;

  /// Nobody has touched anything since the card came.
  bool _unseen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _servers.addListener(_firstLook);
    _enabled?.addListener(_enabledChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final desk = Provider.of<HandoffDesk?>(context, listen: false);
    if (identical(desk, _desk)) return;
    _desk?.removeListener(_offerChanged);
    _desk = desk?..addListener(_offerChanged);
    _firstLook();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _servers.removeListener(_firstLook);
    _enabled?.removeListener(_enabledChanged);
    _desk?.removeListener(_offerChanged);
    _timer?.cancel();
    _lookAgain?.cancel();
    _stopWaiting();
    _shown.dispose();
    _scope.dispose();
    super.dispose();
  }

  JellyfinClient? get _client =>
      _servers.serverManager.visibleOnlineClients.values.whereType<JellyfinClient>().firstOrNull;

  void _firstLook() {
    if (_lookedAt == null && _client != null) _look();
  }

  void _enabledChanged() {
    if (_enabled?.value ?? true) {
      _look();
    } else {
      _desk?.dismiss();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || _client == null) return;
    final lookedAt = _lookedAt;
    if (lookedAt == null || DateTime.now().difference(lookedAt) >= _betweenLooks) _look();
  }

  void _look({bool retry = true}) {
    _lookedAt = DateTime.now();
    _lookAgain?.cancel();
    unawaited(
      _desk?.look().then((answered) {
        // A phone just woken up may not have its network back yet.
        if (!answered && retry && mounted) _lookAgain = Timer(const Duration(seconds: 4), () => _look(retry: false));
      }),
    );
  }

  bool get _isBadTime {
    final state = WidgetsBinding.instance.lifecycleState;
    return VideoPlayerScreenState.activeGlobalKey != null ||
        (state != null && state != AppLifecycleState.resumed) ||
        OverlaySheetController.openSheetCount.value > 0 ||
        (context.read<WatchTogetherProvider?>()?.isInSession ?? false) ||
        // "Who's watching?" and the profile card lie over it.
        !(ModalRoute.of(context)?.isCurrent ?? true);
  }

  void _offerChanged() {
    final offer = _desk?.offer;
    final card = _card;
    if (offer == null) {
      _timer?.cancel();
      if (card != null) unawaited(_leave());
    } else if (card != null && offer.spot.isSameViewingAs(card.offer.spot)) {
      setState(() => _card = (offer: offer, item: card.item));
      if (_shown.status == AnimationStatus.reverse || _shown.isDismissed) _enter();
    } else {
      unawaited(_open(offer));
    }
  }

  Future<void> _open(HandoffOffer offer) async {
    if (_card != null) await _leave();
    final client = _client;
    if (!mounted || client == null) return;
    MediaItem? item;
    try {
      item = await client.fetchItem(offer.spot.itemId);
    } catch (error) {
      appLogger.d('The title to go on with could not be loaded', error: error);
    }
    if (!mounted) return;
    // By now it may have gone on, or another one may have taken its place.
    final now = _desk?.offer;
    if (item == null || now == null || !now.spot.isSameViewingAs(offer.spot)) return;
    // Pages that show how far in it is learn of it too.
    WatchStateNotifier().notifyProgress(
      item: item,
      viewOffset: now.spot.position.inMilliseconds,
      duration: now.spot.duration.inMilliseconds,
      cacheServerId: client.cacheServerId,
      watchedThreshold: client.watchedThreshold,
      serverAcknowledged: true,
    );
    _enterWhenFree(now, item);
  }

  void _enterWhenFree(HandoffOffer offer, MediaItem item) {
    _timer?.cancel();
    if (_isBadTime) {
      _timer = Timer(_again, () {
        final now = _desk?.offer;
        if (mounted && now != null && now.spot.isSameViewingAs(offer.spot)) _enterWhenFree(now, item);
      });
      return;
    }
    setState(() => _card = (offer: offer, item: item));
    _enter();
  }

  void _enter() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _shown.value = 1;
    } else {
      unawaited(_shown.forward(from: _shown.isDismissed ? 0 : null));
    }
    if (PlatformDetector.isTV()) {
      _focusedBefore = FocusManager.instance.primaryFocus;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _card != null) _scope.requestFocus();
      });
    }
    _waitForSomeone();
    _countDown();
  }

  void _countDown() {
    _timer?.cancel();
    _timer = Timer((_card?.offer.leftHere ?? false) ? _staysAfterLeaving : _stays, _letGo);
  }

  /// The app can be open where nobody is, as on the PC while someone stops a
  /// film in the living room. The card waits for them to come.
  void _waitForSomeone() {
    if (_unseen) return;
    _unseen = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointerUsed);
    HardwareKeyboard.instance.addHandler(_keyUsed);
  }

  void _stopWaiting() {
    if (!_unseen) return;
    _unseen = false;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointerUsed);
    HardwareKeyboard.instance.removeHandler(_keyUsed);
  }

  void _someoneIsHere() {
    _stopWaiting();
    if (_card != null && !_taking) _countDown();
  }

  void _pointerUsed(PointerEvent event) {
    if (event is PointerHoverEvent || event is PointerDownEvent || event is PointerSignalEvent) _someoneIsHere();
  }

  bool _keyUsed(KeyEvent event) {
    _someoneIsHere();
    return false;
  }

  void _letGo() {
    if (_taking) return;
    if (_hovered || _unseen) {
      _timer = Timer(_again, _letGo);
    } else {
      _desk?.dismiss();
    }
  }

  Future<void> _leave() async {
    _timer?.cancel();
    _stopWaiting();
    // Taken away under the pointer, it is not told of its leaving.
    _hovered = false;
    if (_scope.hasFocus && (_focusedBefore?.context?.mounted ?? false)) _focusedBefore?.requestFocus();
    _focusedBefore = null;
    await _shown.reverse();
    if (mounted && !_shown.isAnimating) setState(() => _card = null);
  }

  /// It is off the screen already.
  void _swiped() {
    _timer?.cancel();
    _stopWaiting();
    _shown.value = 0;
    setState(() => _card = null);
    _desk?.dismiss();
  }

  Future<void> _take() async {
    final card = _card;
    final desk = _desk;
    if (card == null || desk == null || _taking) return;
    setState(() => _taking = true);
    try {
      final position = await desk.take(card.offer);
      final context = widget.navigator.currentContext;
      if (context == null || !context.mounted) return;
      unawaited(
        navigateToVideoPlayer(
          context,
          metadata: card.item.copyWith(viewOffsetMs: position.inMilliseconds),
          initialPosition: position,
          startsExactly: true,
          resolveWatchState: false,
        ),
      );
    } catch (error, stackTrace) {
      appLogger.w('Could not go on from another device', error: error, stackTrace: stackTrace);
      showMainSnackBar(t.handoff.failed);
    } finally {
      if (mounted) setState(() => _taking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final card = _card;
    if (card == null) return const SizedBox.shrink();
    final narrow = !PlatformDetector.shouldUseSideNavigation(context) && PlatformDetector.isPhone(context);
    final padding = MediaQuery.paddingOf(context);
    final (navBar, navRail, player) = context.select<MiniPlayerInsetController?, (double, double, double)>(
      (c) => (c?.bottomInset ?? 0, c?.startInset ?? 0, c?.overlayHeight ?? 0),
    );
    final move = CurvedAnimation(parent: _shown, curve: Curves.easeOutQuint, reverseCurve: Curves.easeInCubic);
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        narrow ? 12 + navRail : 24,
        12,
        narrow ? 12 : 24,
        player + (navBar > 0 ? navBar + 12 : padding.bottom + (narrow ? 12 : 24)),
      ),
      child: Align(
        alignment: narrow ? Alignment.bottomCenter : AlignmentDirectional.bottomEnd,
        child: AnimatedBuilder(
          animation: move,
          builder: (context, child) => Transform.translate(
            // From where the other device is: beside this one, or in the hand.
            offset: narrow ? Offset(0, (1 - move.value) * 160) : Offset((1 - move.value) * 220, 0),
            child: Opacity(opacity: move.value.clamp(0.0, 1.0), child: child),
          ),
          child: FocusScope(
            node: _scope,
            onKeyEvent: (_, event) => handleBackKeyAction(event, () => _desk?.dismiss()),
            child: _Swipeable(
              // On a phone it can also be pushed away, down to where it came from.
              enabled: narrow,
              isFree: () => !_taking,
              id: '${card.offer.spot.device.id}/${card.offer.spot.began}',
              onSwiped: _swiped,
              child: MouseRegion(
                onEnter: (_) => _hovered = true,
                onExit: (_) => _hovered = false,
                child: HandoffCard(
                  offer: card.offer,
                  item: card.item,
                  client: _client,
                  here: deviceKindHere(),
                  drawn: _shown,
                  busy: _taking,
                  onTake: _take,
                  onDismiss: () => _desk?.dismiss(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Swipeable extends StatelessWidget {
  const _Swipeable({
    required this.enabled,
    required this.isFree,
    required this.id,
    required this.onSwiped,
    required this.child,
  });

  final bool enabled;

  /// Whether it can go right now.
  final bool Function() isFree;
  final String id;
  final VoidCallback onSwiped;
  final Widget child;

  @override
  Widget build(BuildContext context) => Dismissible(
    key: ValueKey(id),
    direction: enabled ? DismissDirection.down : DismissDirection.none,
    resizeDuration: null,
    confirmDismiss: (_) async => isFree(),
    onDismissed: (_) => onSwiped(),
    child: child,
  );
}
