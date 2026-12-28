import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:openwatchparty/openwatchparty.dart' as owp;
import 'package:provider/provider.dart';

import '../../focus/focusable_button.dart';
import '../../focus/focusable_text_field.dart';
import '../../focus/focusable_wrapper.dart';
import '../../focus/key_event_utils.dart';
import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../media/media_item_types.dart';
import '../../mixins/mounted_set_state_mixin.dart';
import '../../providers/discover_provider.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/app_logger.dart';
import '../../utils/dialogs.dart';
import '../../utils/formatters.dart';
import '../../utils/media_navigation_helper.dart';
import '../../utils/platform_detector.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_menu.dart';
import '../../widgets/dialog_action_button.dart';
import '../../widgets/focusable_list_tile.dart';
import '../../widgets/home_stage.dart' show MediaFacts;
import '../../widgets/loading_indicator_box.dart';
import '../../widgets/overlay_sheet.dart';
import '../../widgets/poster_wall.dart';
import '../providers/watch_together_provider.dart';
import '../services/movie_night.dart';
import '../services/recent_rooms_service.dart';
import '../services/tonight_titles.dart';
import '../services/vote_slip.dart';
import '../widgets/cinema_screen.dart';
import '../widgets/cinema_seats.dart';
import '../widgets/room_code_field.dart';
import '../widgets/room_remote.dart';
import '../widgets/vote_ballot.dart';
import '../widgets/watch_labels.dart';
import '../widgets/watch_panel.dart';
import '../widgets/watch_room_sections.dart';
import 'title_picker_screen.dart';

enum _View { lobby, connecting, room }

/// What the user is getting into a room with.
sealed class _Attempt {
  const _Attempt();
}

final class _Creating extends _Attempt {
  const _Creating();
}

final class _Joining extends _Attempt {
  const _Joining(this.code, {this.typed = false});

  final String code;

  /// From the code boxes, which then also show why it failed.
  final bool typed;
}

/// Watch Together. Out of a room: open one, with a title and who may control
/// it, or join one by its code. In a room: its screen, the people before it,
/// and its options.
class WatchTogetherScreen extends StatefulWidget {
  const WatchTogetherScreen({super.key});

  @override
  State<WatchTogetherScreen> createState() => _WatchTogetherScreenState();
}

class _WatchTogetherScreenState extends State<WatchTogetherScreen> with MountedSetStateMixin {
  _Attempt? _attempt;
  String? _error;
  String? _codeError;
  bool _everyoneControls = false;

  Future<void> _run(_Attempt attempt, Future<void> Function(WatchTogetherProvider provider) action) async {
    if (_attempt != null) return;
    final provider = context.read<WatchTogetherProvider>();
    final typed = attempt is _Joining && attempt.typed;
    void failed(String message) => setStateIfMounted(() => typed ? _codeError = message : _error = message);
    setState(() {
      _attempt = attempt;
      _error = null;
      _codeError = null;
    });
    try {
      await action(provider);
    } on owp.PartyException catch (error) {
      if (error.code != owp.ErrorCode.cancelled) failed(watchErrorText(error.code));
    } catch (error, stackTrace) {
      appLogger.w('WatchTogether: room attempt failed', error: error, stackTrace: stackTrace);
      failed(t.watchTogether.errors.generic);
    } finally {
      setStateIfMounted(() => _attempt = null);
    }
  }

  void _create() => unawaited(
    _run(const _Creating(), (provider) async {
      await provider.createRoom();
      if (_everyoneControls) provider.setControl(owp.Control.everyone);
    }),
  );

  void _join(String code) => unawaited(_run(_Joining(code, typed: true), (provider) => provider.joinRoom(code)));

  /// A recent code joins its room, or makes the room again when it ended.
  void _joinRecent(String code) => unawaited(_run(_Joining(code), (provider) => provider.joinRoom(code, create: true)));

  /// Backing out of the page stops what is under way, so that nobody lands in
  /// a room they turned away from.
  void _onPopped(bool didPop, Object? _) {
    if (didPop && _attempt != null) context.read<WatchTogetherProvider>().leave();
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final view = context.select<WatchTogetherProvider, _View>(
      (provider) => switch (provider.connection) {
        owp.Connection.connected || owp.Connection.reconnecting => _View.room,
        // The code boxes keep what was typed while they wait.
        owp.Connection.connecting => switch (_attempt) {
          _Joining(typed: true) => _View.lobby,
          _ => _View.connecting,
        },
        owp.Connection.idle || owp.Connection.ended => _View.lobby,
      },
    );
    final attempt = _attempt;
    final Widget body = switch (view) {
      _View.lobby => _LobbyView(
        attempt: attempt,
        error: _error,
        codeError: _codeError,
        everyoneControls: _everyoneControls,
        onControlChanged: (everyone) => setState(() => _everyoneControls = everyone),
        onCreate: _create,
        onJoin: _join,
        onJoinRecent: _joinRecent,
      ),
      _View.connecting => _ConnectingView(attempt: attempt),
      _View.room => const _RoomView(),
    };
    final edge = PlatformDetector.usesTopNavigation(context)
        ? PlatformDetector.desktopPageGutter
        : MediaQuery.sizeOf(context).width < 600
        ? 16.0
        : 32.0;
    return OverlaySheetHost(
      canPop: true,
      child: PopScope(
        onPopInvokedWithResult: _onPopped,
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (_, event) => handleBackKeyNavigation(context, event),
          child: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                const AuroraGlow(),
                if (view != _View.room) ...[
                  const Opacity(opacity: 0.42, child: PosterWall()),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [tk.bg.withValues(alpha: 0.55), tk.bg.withValues(alpha: 0.92), tk.bg],
                        stops: const [0, 0.55, 1],
                      ),
                    ),
                  ),
                ],
                SafeArea(
                  bottom: false,
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(edge, 20, edge, 40),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1240),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const _PageHeader(),
                            const SizedBox(height: 22),
                            _Arrival(key: ValueKey(view), child: body),
                          ],
                        ),
                      ),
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

class _PageHeader extends StatelessWidget {
  const _PageHeader();

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    void back() => Navigator.of(context).maybePop();
    return Row(
      children: [
        ExcludeFocus(
          child: GlassButton(
            onPressed: back,
            size: 44,
            round: true,
            tooltip: t.common.back,
            child: const AppIcon(Symbols.arrow_back_rounded, fill: 1),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            t.watchTogether.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: compact ? 20 : 22, fontWeight: FontWeight.w700, letterSpacing: -0.3),
          ),
        ),
      ],
    );
  }
}

/// Lifts a view into place as it takes over the page.
class _Arrival extends StatelessWidget {
  const _Arrival({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 520),
      curve: Easing.emphasizedDecelerate,
      child: child,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(offset: Offset(0, 24 * (1 - value)), child: child),
      ),
    );
  }
}

/// Side by side where there is room, one above the other otherwise.
class _TwoColumns extends StatelessWidget {
  const _TwoColumns({required this.main, required this.side});

  final Widget main;
  final Widget side;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth < 860) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [main, const SizedBox(height: 20), side],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: main),
          const SizedBox(width: 28),
          SizedBox(width: (constraints.maxWidth * 0.32).clamp(320.0, 400.0), child: side),
        ],
      );
    },
  );
}

/// A pill button with an icon, for keys as well as the mouse.
class _PageButton extends StatelessWidget {
  const _PageButton({
    required this.label,
    required this.onPressed,
    this.icon,
    this.main = false,
    this.busy = false,
    this.autofocus = false,
    this.height = 46,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;

  /// The one thing to do here.
  final bool main;
  final bool busy;
  final bool autofocus;
  final double height;

  @override
  Widget build(BuildContext context) {
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (busy) ...[
          const LoadingIndicatorBox(size: 18),
          const SizedBox(width: 10),
        ] else if (icon case final icon?) ...[
          AppIcon(icon, fill: 1, size: main ? 22 : 19),
          const SizedBox(width: 8),
        ],
        Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
      ],
    );
    return FocusableButton(
      useBackgroundFocus: true,
      autofocus: autofocus,
      onPressed: onPressed,
      child: main
          ? AuroraButton(height: height, onPressed: onPressed, child: content)
          : GlassButton(size: height, onPressed: onPressed, child: content),
    );
  }
}

/// Choosing what to watch, by hand or by luck.
List<Widget> _choosingActions(BuildContext context, {bool main = false}) {
  final provider = context.read<WatchTogetherProvider>();
  final planned = provider.plannedTitle;
  final shelves = tonightShelves(context.read<DiscoverProvider?>());

  Future<void> choose() async {
    final chosen = await Navigator.of(
      context,
    ).push<MediaItem>(MaterialPageRoute<MediaItem>(builder: (_) => const TitlePickerScreen()));
    if (chosen != null) provider.planTitle(chosen);
  }

  return [
    _PageButton(
      label: planned == null ? t.watchTogether.chooseTitle : t.watchTogether.changeTitle,
      icon: planned == null ? Symbols.movie_rounded : Symbols.swap_horiz_rounded,
      main: main && planned == null,
      onPressed: () => unawaited(choose()),
    ),
    if (surpriseFrom(shelves) != null)
      _PageButton(
        label: t.watchTogether.surprise,
        icon: Symbols.casino_rounded,
        onPressed: () => provider.planTitle(surpriseFrom(shelves, current: provider.plannedTitle)),
      ),
  ];
}

String _titleOf(MediaItem item) => item.grandparentTitle ?? item.displayTitle;

Widget _factsOf(BuildContext context, MediaItem item) {
  final episode = item.isEpisode ? formatSeasonEpisodeLabel(item.parentIndex, item.index) : null;
  if (episode == null) return MediaFacts(item: item);
  return Text(
    toBulletedString([episode, ?item.title]),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(color: tokens(context).text.withValues(alpha: 0.85), fontSize: 15, fontWeight: FontWeight.w600),
  );
}

// ---------------------------------------------------------------------------
// Out of a room

class _LobbyView extends StatelessWidget {
  const _LobbyView({
    required this.attempt,
    required this.error,
    required this.codeError,
    required this.everyoneControls,
    required this.onControlChanged,
    required this.onCreate,
    required this.onJoin,
    required this.onJoinRecent,
  });

  final _Attempt? attempt;
  final String? error;
  final String? codeError;
  final bool everyoneControls;
  final ValueChanged<bool> onControlChanged;
  final VoidCallback onCreate;
  final ValueChanged<String> onJoin;
  final ValueChanged<String> onJoinRecent;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<WatchTogetherProvider>();
    final tk = tokens(context);
    final compact = MediaQuery.sizeOf(context).width < 600;
    final attempt = this.attempt;
    final busy = attempt != null;
    final relay = provider.customRelayBaseUrl;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          t.watchTogether.lobbyTitle,
          style: TextStyle(
            color: tk.text,
            fontSize: compact ? 30 : 46,
            height: 1.08,
            fontWeight: FontWeight.w800,
            letterSpacing: compact ? -0.8 : -1.5,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          t.watchTogether.description,
          style: TextStyle(color: tk.textMuted, fontSize: compact ? 15 : 17, height: 1.45),
        ),
        if (error case final error?) ...[const SizedBox(height: 18), _ErrorNote(error)],
        SizedBox(height: compact ? 22 : 30),
        _TwoColumns(
          main: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _TonightScreen(),
              const SizedBox(height: 18),
              Wrap(
                spacing: 28,
                runSpacing: 18,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  ControlChoice(everyone: everyoneControls, onChanged: busy ? null : onControlChanged),
                  _PageButton(
                    label: attempt is _Creating ? t.watchTogether.creatingRoom : t.watchTogether.createRoom,
                    icon: Symbols.theaters_rounded,
                    main: true,
                    autofocus: true,
                    height: 50,
                    busy: attempt is _Creating,
                    onPressed: busy ? null : onCreate,
                  ),
                ],
              ),
            ],
          ),
          side: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              WatchPanel(
                title: t.watchTogether.haveCode,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      t.watchTogether.enterRoomCode,
                      style: TextStyle(fontSize: 14, height: 1.4, color: tk.textMuted),
                    ),
                    const SizedBox(height: 16),
                    RoomCodeField(
                      onJoin: onJoin,
                      onCancel: provider.leave,
                      enabled: !busy,
                      joining: attempt is _Joining && attempt.typed,
                      error: codeError,
                    ),
                  ],
                ),
              ),
              _RecentRooms(
                joining: attempt is _Joining && !attempt.typed ? attempt.code : null,
                onJoin: busy ? null : onJoinRecent,
              ),
              const SizedBox(height: 16),
              Text(
                relay == null ? t.watchTogether.relayPublic : t.watchTogether.relayCustom(url: relay),
                style: TextStyle(fontSize: 12.5, height: 1.4, color: tk.textMuted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ErrorNote extends StatelessWidget {
  const _ErrorNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: scheme.errorContainer, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          AppIcon(Symbols.error_rounded, fill: 1, color: scheme.onErrorContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: TextStyle(color: scheme.onErrorContainer)),
          ),
        ],
      ),
    );
  }
}

/// The screen before the room exists: what to watch, or posters to choose
/// from.
class _TonightScreen extends StatelessWidget {
  const _TonightScreen();

  @override
  Widget build(BuildContext context) {
    final planned = context.select<WatchTogetherProvider, MediaItem?>((provider) => provider.plannedTitle);
    final shelves = tonightShelves(context.watch<DiscoverProvider?>());
    return CinemaScreen(
      item: planned,
      posters: shelves.isEmpty ? const [] : shelves.first.items,
      label: planned == null ? null : t.watchTogether.upNext,
      title: planned == null ? t.watchTogether.tonight : _titleOf(planned),
      details: planned == null
          ? Text(t.watchTogether.tonightHint, style: TextStyle(fontSize: 15, color: tokens(context).textMuted))
          : _factsOf(context, planned),
      actions: _choosingActions(context),
    );
  }
}

class _RecentRooms extends StatefulWidget {
  const _RecentRooms({required this.joining, required this.onJoin});

  /// The code being joined from here.
  final String? joining;
  final ValueChanged<String>? onJoin;

  @override
  State<_RecentRooms> createState() => _RecentRoomsState();
}

class _RecentRoomsState extends State<_RecentRooms> with MountedSetStateMixin {
  /// More than anyone goes back to; the rest is still remembered.
  static const _shown = 5;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<WatchTogetherProvider>();
    final profileId = provider.profileId;
    final relayScope = provider.relayScope;
    if (profileId == null) return const SizedBox.shrink();
    final rooms = RecentRoomsService.getRecentRooms(profileId: profileId, relayScope: relayScope);
    if (rooms.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: WatchPanel(
        title: t.watchTogether.recentRooms,
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Column(
          children: [
            for (final room in rooms.take(_shown))
              _RecentRoomTile(
                room: room,
                joining: widget.joining == room.code,
                onJoin: widget.onJoin == null ? null : () => widget.onJoin!(room.code),
                onRename: () => unawaited(_rename(room, profileId, relayScope)),
                onRemove: () => unawaited(_remove(room, profileId, relayScope)),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _rename(RecentRoom room, String profileId, String relayScope) async {
    final name = await showScopedDialog<String>(
      context: context,
      builder: (_) => _RenameRoomDialog(room: room),
    );
    if (name == null) return;
    final trimmed = name.trim();
    await RecentRoomsService.renameRoom(
      room.code,
      trimmed.isEmpty ? null : trimmed,
      profileId: profileId,
      relayScope: relayScope,
    );
    setStateIfMounted(() {});
  }

  Future<void> _remove(RecentRoom room, String profileId, String relayScope) async {
    await RecentRoomsService.removeRoom(room.code, profileId: profileId, relayScope: relayScope);
    setStateIfMounted(() {});
  }
}

class _RecentRoomTile extends StatelessWidget {
  const _RecentRoomTile({
    required this.room,
    required this.joining,
    required this.onJoin,
    required this.onRename,
    required this.onRemove,
  });

  final RecentRoom room;
  final bool joining;
  final VoidCallback? onJoin;
  final VoidCallback onRename;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final code = owp.formatCode(room.code);
    final name = room.name;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: FocusableWrapper(
        useBackgroundFocus: true,
        borderRadius: 12,
        // Hold Select/OK for rename and remove on TV, as on media cards.
        enableLongPress: true,
        // The wrapper owns the keys; the tile and its menu button must not
        // take focus from it.
        descendantsAreFocusable: false,
        onSelect: onJoin,
        onLongPress: () => _showActions(context),
        child: Material(
          type: MaterialType.transparency,
          child: ListTile(
            shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
            leading: joining ? const LoadingIndicatorBox(size: 24) : const AppIcon(Symbols.theaters_rounded, fill: 1),
            title: Text(name ?? code, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: name == null ? null : Text(code, style: const TextStyle(fontFamily: 'monospace')),
            trailing: IconButton(
              tooltip: t.watchTogether.roomActions,
              icon: const AppIcon(Symbols.more_vert_rounded),
              onPressed: () => _showActions(context),
            ),
            onTap: onJoin,
            onLongPress: () => _showActions(context),
          ),
        ),
      ),
    );
  }

  void _showActions(BuildContext context) {
    unawaited(
      OverlaySheetController.showAdaptive<void>(
        context,
        builder: (_) => AppMenuSheet<String>(
          title: room.name ?? owp.formatCode(room.code),
          focusFirstItem: true,
          entries: [
            AppMenuItem(value: 'rename', icon: Symbols.edit_rounded, label: t.watchTogether.renameRoom),
            AppMenuItem(
              value: 'remove',
              icon: Symbols.delete_rounded,
              label: t.watchTogether.removeRoom,
              destructive: true,
            ),
          ],
          onSelected: (value) {
            if (value == 'rename') {
              onRename();
            } else {
              onRemove();
            }
          },
        ),
      ),
    );
  }
}

class _RenameRoomDialog extends StatefulWidget {
  const _RenameRoomDialog({required this.room});

  final RecentRoom room;

  @override
  State<_RenameRoomDialog> createState() => _RenameRoomDialogState();
}

class _RenameRoomDialogState extends State<_RenameRoomDialog> {
  late final _controller = TextEditingController(text: widget.room.name ?? '');
  final _fieldFocusNode = FocusNode(debugLabel: 'WatchTogetherRenameField');
  final _cancelFocusNode = FocusNode(debugLabel: 'WatchTogetherRenameCancel');
  final _saveFocusNode = FocusNode(debugLabel: 'WatchTogetherRenameSave');

  @override
  void dispose() {
    _fieldFocusNode.dispose();
    _cancelFocusNode.dispose();
    _saveFocusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(t.watchTogether.renameRoom),
      content: FocusableTextField(
        controller: _controller,
        focusNode: _fieldFocusNode,
        autofocus: true,
        decoration: InputDecoration(hintText: owp.formatCode(widget.room.code)),
        onNavigateDown: _saveFocusNode.requestFocus,
        onSubmitted: (value) => Navigator.pop(context, value),
      ),
      actions: [
        DialogActionButton(
          focusNode: _cancelFocusNode,
          onPressed: () => Navigator.pop(context),
          onNavigateUp: _fieldFocusNode.requestFocus,
          onNavigateRight: _saveFocusNode.requestFocus,
          label: t.common.cancel,
        ),
        DialogActionButton(
          focusNode: _saveFocusNode,
          onPressed: () => Navigator.pop(context, _controller.text),
          onNavigateUp: _fieldFocusNode.requestFocus,
          onNavigateLeft: _cancelFocusNode.requestFocus,
          isPrimary: true,
          label: t.common.save,
        ),
      ],
    );
  }
}

/// A create or join under way, with cancel.
class _ConnectingView extends StatelessWidget {
  const _ConnectingView({required this.attempt});

  final _Attempt? attempt;

  @override
  Widget build(BuildContext context) {
    final label = switch (attempt) {
      null => t.watchTogether.connecting,
      _Creating() => t.watchTogether.creatingRoom,
      _Joining() => t.watchTogether.joiningRoom,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 120),
      child: Column(
        children: [
          const LoadingIndicatorBox(size: 44),
          const SizedBox(height: 26),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 26),
          _PageButton(label: t.common.cancel, autofocus: true, onPressed: context.read<WatchTogetherProvider>().leave),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// In a room

class _RoomView extends StatelessWidget {
  const _RoomView();

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<WatchTogetherProvider>();
    final copy = provider.roomCopy;
    // Only what the screen cannot say: that there is a copy to choose, or none.
    final state = provider.state;
    final showsMatch =
        provider.hasMedia &&
        copy?.id != '' &&
        (state.match?.state != owp.MatchState.matched || state.candidates.length > 1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (provider.isReconnecting) ...[const WatchReconnectingBanner(), const SizedBox(height: 16)],
        _TwoColumns(
          main: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (provider.hasMedia)
                const _PlayingScreen()
              else if (provider.movieNight.isOpen || provider.movieNight.isDecided) ...[
                const _VoteScreen(),
                const SizedBox(height: 20),
                const VoteBallot(),
                const SizedBox(height: 14),
              ] else
                const _WaitingScreen(),
              const CinemaSeats(),
              if (showsMatch) ...[const SizedBox(height: 22), const WatchPanel(child: WatchMatchSection())],
            ],
          ),
          side: const _RoomOptions(),
        ),
      ],
    );
  }
}

/// Nothing plays yet: the host chooses and starts, everyone else waits.
class _WaitingScreen extends StatelessWidget {
  const _WaitingScreen();

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<WatchTogetherProvider>();
    final shelves = tonightShelves(context.watch<DiscoverProvider?>());
    final posters = shelves.isEmpty ? const <MediaItem>[] : shelves.first.items;
    final muted = TextStyle(fontSize: 15, height: 1.4, color: tokens(context).textMuted);
    if (!provider.isHost) {
      final host = provider.host?.name;
      return CinemaScreen(
        posters: posters,
        title: host == null ? t.watchTogether.nothingPlaying : t.watchTogether.hostChoosing(name: host),
        details: Text(t.watchTogether.nothingPlayingGuest, style: muted),
      );
    }
    final planned = provider.plannedTitle;
    if (planned == null) {
      return CinemaScreen(
        posters: posters,
        title: t.watchTogether.tonight,
        details: Text(t.watchTogether.nothingPlayingHost, style: muted),
        actions: [..._choosingActions(context, main: true), ..._voteAction(provider)],
      );
    }
    return CinemaScreen(
      item: planned,
      label: t.watchTogether.upNext,
      title: _titleOf(planned),
      details: _factsOf(context, planned),
      actions: [_StartButton(planned), ..._choosingActions(context), ..._voteAction(provider)],
    );
  }
}

/// Lets the room decide instead, where a vote can run.
List<Widget> _voteAction(WatchTogetherProvider provider, {bool again = false}) {
  final vote = provider.movieNight;
  return [
    if (vote.canStart || vote.isStarting)
      _PageButton(
        label: again ? t.watchTogether.vote.again : t.watchTogether.vote.start,
        icon: Symbols.how_to_vote_rounded,
        busy: vote.isStarting,
        onPressed: vote.isStarting ? null : () => unawaited(vote.start()),
      ),
  ];
}

/// Starts [item] for the room.
class _StartButton extends StatelessWidget {
  const _StartButton(this.item);

  final MediaItem item;

  @override
  Widget build(BuildContext context) => _PageButton(
    // A series opens its page, where the episode is chosen.
    label: item.isShow ? t.watchTogether.chooseEpisode : t.watchTogether.startForEveryone,
    icon: item.isShow ? Symbols.playlist_play_rounded : Symbols.play_arrow_rounded,
    main: true,
    autofocus: true,
    onPressed: () => unawaited(navigateToMediaItem(context, item, playDirectly: !item.isShow)),
  );
}

/// The vote on what to watch, and then what won it.
class _VoteScreen extends StatelessWidget {
  const _VoteScreen();

  Future<void> _suggest(BuildContext context, MovieNight vote) async {
    final chosen = await Navigator.of(
      context,
    ).push<MediaItem>(MaterialPageRoute<MediaItem>(builder: (_) => const TitlePickerScreen()));
    if (chosen != null) vote.suggest(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<WatchTogetherProvider>();
    final vote = provider.movieNight;
    final ballot = vote.ballot;
    final leaders = MovieNight.leadersOf(ballot);
    final muted = TextStyle(fontSize: 15, height: 1.4, color: tokens(context).textMuted);
    const icon = AppIcon(Symbols.how_to_vote_rounded, fill: 1, size: 16);

    if (vote.isDecided) {
      final item = vote.winner?.item;
      final host = provider.host?.name;
      return CinemaScreen(
        item: item,
        label: t.watchTogether.vote.winner,
        labelIcon: icon,
        title: item == null ? t.watchTogether.vote.notVisible : _titleOf(item),
        details: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (item != null) _factsOf(context, item),
            if (leaders.length > 1) ...[const SizedBox(height: 6), Text(t.watchTogether.vote.drawn, style: muted)],
            if (!provider.isHost && host != null) ...[
              const SizedBox(height: 6),
              Text(t.watchTogether.vote.waitingForHost(name: host), style: muted),
            ],
          ],
        ),
        actions: [
          if (provider.isHost) ...[
            if (item != null) _StartButton(item),
            ..._voteAction(provider, again: true),
            _PageButton(label: t.common.close, icon: Symbols.close_rounded, onPressed: vote.cancel),
          ],
        ],
      );
    }

    final voted = vote.voted;
    // Someone whose app closed stays in the room for a while.
    final expected = provider.participants.where((person) => person.connected || voted.contains(person.peerId)).length;
    final left = vote.suggestionsLeft;
    final shelves = tonightShelves(context.watch<DiscoverProvider?>());
    return CinemaScreen(
      low: ballot.isNotEmpty,
      posters: ballot.isNotEmpty
          ? [for (final title in ballot) ?title.item]
          : shelves.isEmpty
          ? const []
          : shelves.first.items,
      label: t.watchTogether.vote.label,
      labelIcon: icon,
      title: t.watchTogether.vote.title,
      details: Text(
        ballot.isEmpty
            ? t.watchTogether.vote.emptyHint(count: VoteSlip.maxSuggestions)
            : [
                t.watchTogether.vote.progress(count: voted.length, total: expected),
                if (left <= 0) t.watchTogether.vote.noSuggestionsLeft,
              ].join('\n'),
        style: muted,
      ),
      actions: [
        _PageButton(
          label: t.watchTogether.vote.suggest,
          icon: Symbols.add_rounded,
          main: leaders.isEmpty || !provider.isHost,
          autofocus: true,
          onPressed: left <= 0 ? null : () => unawaited(_suggest(context, vote)),
        ),
        if (provider.isHost) ...[
          _PageButton(
            label: t.watchTogether.vote.decide,
            icon: Symbols.trophy_rounded,
            main: leaders.isNotEmpty,
            onPressed: leaders.isEmpty ? null : provider.decideVote,
          ),
          _PageButton(label: t.watchTogether.vote.cancel, icon: Symbols.close_rounded, onPressed: vote.cancel),
        ],
      ],
    );
  }
}

/// What the room is watching, and the remote for it.
class _PlayingScreen extends StatelessWidget {
  const _PlayingScreen();

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<WatchTogetherProvider>();
    final media = provider.media;
    if (media == null) return const SizedBox.shrink();
    final (label, icon) = switch (provider.room?.phase) {
      owp.Phase.playing => (t.watchTogether.phasePlaying, Symbols.play_arrow_rounded),
      owp.Phase.waiting => (t.watchTogether.phaseWaiting, Symbols.hourglass_rounded),
      _ => (t.watchTogether.phasePaused, Symbols.pause_rounded),
    };
    return CinemaScreen(
      item: provider.roomCopy?.ref.item,
      label: label,
      labelIcon: AppIcon(icon, fill: 1, size: 16),
      title: watchMediaTitle(media),
      details: media.kind == owp.MediaKind.video
          ? Text(
              t.watchTogether.notShareable,
              style: TextStyle(fontSize: 14, height: 1.4, color: tokens(context).textMuted),
            )
          : null,
      actions: [
        if (provider.canJoinPlayback)
          _PageButton(
            label: t.watchTogether.joinCurrentPlayback,
            icon: Symbols.play_arrow_rounded,
            main: true,
            autofocus: true,
            onPressed: () => unawaited(provider.openRoomCopy()),
          ),
        if (provider.isHost)
          _PageButton(label: t.watchTogether.stopMedia, icon: Symbols.stop_rounded, onPressed: provider.stopMedia),
      ],
      controls: const RoomRemote(),
    );
  }
}

/// The code to come in by, and who runs the room.
class _InvitePanel extends StatelessWidget {
  const _InvitePanel();

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<WatchTogetherProvider>();
    final tk = tokens(context);
    final code = provider.formattedRoomCode ?? '';
    final host = provider.host?.name;
    return WatchPanel(
      title: t.watchTogether.roomCode,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            label: code,
            child: RoomCodeBoxes(symbols: code.replaceAll('-', '')),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _PageButton(
                label: t.watchTogether.shareInvite,
                icon: Symbols.person_add_rounded,
                height: 44,
                main: true,
                autofocus: true,
                onPressed: () => unawaited(shareRoomInvite(context, code)),
              ),
              _PageButton(
                label: t.watchTogether.copyCode,
                icon: Symbols.content_copy_rounded,
                height: 44,
                onPressed: () => unawaited(copyRoomCode(context, code)),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            toBulletedString([
              if (provider.isHost)
                t.watchTogether.youAreHost
              else if (host != null)
                t.watchTogether.hostedBy(name: host),
              provider.control == owp.Control.everyone
                  ? t.watchTogether.anyoneCanControl
                  : t.watchTogether.hostControlsPlayback,
              if (provider.isLocked) t.watchTogether.roomLocked,
            ]),
            style: TextStyle(fontSize: 13, height: 1.4, color: tk.textMuted),
          ),
        ],
      ),
    );
  }
}

/// The code to come in by, the host's choices, and the way out.
class _RoomOptions extends StatelessWidget {
  const _RoomOptions();

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<WatchTogetherProvider>();
    final everyone = provider.control == owp.Control.everyone;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _InvitePanel(),
        if (provider.isHost) ...[
          const SizedBox(height: 16),
          WatchPanel(
            title: t.watchTogether.roomSettings,
            padding: const EdgeInsets.only(top: 20, bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: ControlChoice(
                    everyone: everyone,
                    onChanged: (value) => provider.setControl(value ? owp.Control.everyone : owp.Control.host),
                  ),
                ),
                const SizedBox(height: 10),
                FocusableSwitchListTile(
                  title: Text(t.watchTogether.lockRoom),
                  subtitle: Text(t.watchTogether.lockRoomDescription),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                  value: provider.isLocked,
                  onChanged: provider.setLocked,
                ),
              ],
            ),
          ),
        ],
        if (provider.hasMedia) ...[const SizedBox(height: 16), const WatchPanel(child: WatchOffsetSection())],
        const SizedBox(height: 18),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _PageButton(
              label: t.watchTogether.leaveRoom,
              icon: Symbols.logout_rounded,
              height: 44,
              onPressed: () => unawaited(confirmLeaveRoom(context)),
            ),
            if (provider.isHost)
              _PageButton(
                label: t.watchTogether.endRoom,
                icon: Symbols.cancel_rounded,
                height: 44,
                onPressed: () => unawaited(confirmEndRoom(context)),
              ),
          ],
        ),
      ],
    );
  }
}
