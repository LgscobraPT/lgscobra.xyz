import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../focus/card_focus_scope.dart';
import '../focus/dpad_navigator.dart';
import '../focus/focusable_button.dart';
import '../focus/focusable_wrapper.dart';
import '../focus/input_mode_tracker.dart';
import '../focus/key_event_utils.dart';
import '../i18n/strings.g.dart';
import '../profiles/active_profile_provider.dart';
import '../profiles/profile.dart';
import '../profiles/profile_activation.dart';
import '../profiles/profile_avatar.dart';
import '../screens/companion_remote/mobile_remote_screen.dart';
import '../screens/profile/profile_editor_screen.dart';
import '../screens/profile/profile_switch_screen.dart';
import '../screens/profile/profile_teardown.dart';
import '../screens/year_review/year_review_screen.dart';
import '../services/device_performance.dart';
import '../services/fullscreen_state_manager.dart';
import '../theme/aurora.dart';
import '../theme/mono_tokens.dart';
import '../utils/navigation_transitions.dart';
import '../utils/platform_detector.dart';
import 'app_icon.dart';
import 'companion_remote/remote_session_dialog.dart';
import 'language_choice.dart';
import 'language_flag.dart';
import 'overlay_sheet.dart';
import 'window_frame.dart';

/// The active profile's picture. A press opens the profile card, which grows
/// out of the picture and folds back into it.
class ProfileMenuButton extends StatefulWidget {
  const ProfileMenuButton({
    super.key,
    required this.onSettings,
    this.onRefresh,
    this.showYearReview = true,
    this.focusNode,
  });

  final VoidCallback onSettings;

  /// Given by the bar on computers, which leaves refresh, the phone remote and
  /// full screen to this card. Elsewhere those have their own place.
  final VoidCallback? onRefresh;
  final bool showYearReview;

  /// Null where the parent handles focus and keys and calls
  /// [ProfileMenuButtonState.open].
  final FocusNode? focusNode;

  static const double pictureSize = 34;

  @override
  State<ProfileMenuButton> createState() => ProfileMenuButtonState();
}

enum _Choice { edit, add, manage, yearReview, settings, remote, refresh, fullscreen, logout }

class ProfileMenuButtonState extends State<ProfileMenuButton> {
  final _picture = GlobalKey();
  bool _hovered = false;
  bool _focused = false;
  bool _open = false;

  /// The people whose pictures are loaded for the card.
  List<Profile>? _loaded;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final profiles = context.watch<ActiveProfileProvider>();
    if (identical(_loaded, profiles.profiles)) return;
    _loaded = profiles.profiles;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(LanguageFlag.weave());
      for (final profile in profiles.profiles) {
        unawaited(
          ProfileAvatar.preload(
            context,
            profile,
            avatarUrl: profiles.avatarUrlFor(profile.id),
            decodeSize: _ProfileCardState.pictureSize,
          ),
        );
      }
    });
  }

  Future<void> open() async {
    final navigator = Navigator.of(context, rootNavigator: true);
    final box = _picture.currentContext?.findRenderObject();
    if (_open || box is! RenderBox || !box.hasSize) return;
    // Measured on the card's own page: a television shows the app enlarged.
    final page = navigator.overlay?.context.findRenderObject();
    final anchor = MatrixUtils.transformRect(box.getTransformTo(page), Offset.zero & box.size);
    setState(() => _open = true);
    // Players and notices that float above the pages step aside meanwhile.
    OverlaySheetController.openSheetCount.value++;
    final _Choice? choice;
    try {
      choice = await navigator.push(
        _ProfileCardRoute(
          anchor: anchor,
          showYearReview: widget.showYearReview,
          onComputer: widget.onRefresh != null,
          still: MediaQuery.disableAnimationsOf(context),
          barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
        ),
      );
    } finally {
      OverlaySheetController.openSheetCount.value--;
      if (mounted) setState(() => _open = false);
    }
    if (choice != null && mounted) _follow(choice);
  }

  void _follow(_Choice choice) {
    final navigator = Navigator.of(context, rootNavigator: true);
    switch (choice) {
      case _Choice.edit:
        final active = context.read<ActiveProfileProvider>().active;
        if (active != null) unawaited(navigator.push(fadeRoute<void>(ProfileEditorScreen(profile: active))));
      case _Choice.add:
        unawaited(navigator.push(fadeRoute<void>(const ProfileEditorScreen())));
      case _Choice.manage:
        unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const ProfileSwitchScreen())));
      case _Choice.yearReview:
        unawaited(openYearReview(context));
      case _Choice.settings:
        widget.onSettings();
      case _Choice.refresh:
        widget.onRefresh?.call();
      case _Choice.fullscreen:
        unawaited(FullscreenStateManager().toggleFullscreen());
      case _Choice.remote:
        if (PlatformDetector.shouldActAsRemoteHost(context)) {
          unawaited(RemoteSessionDialog.show(context));
        } else {
          unawaited(Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const MobileRemoteScreen())));
        }
      case _Choice.logout:
        unawaited(logoutAllProfiles(context));
    }
  }

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    if (!event.logicalKey.isSelectKey && event.logicalKey != LogicalKeyboardKey.space) return KeyEventResult.ignored;
    if (event is KeyDownEvent) unawaited(open());
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final profiles = context.watch<ActiveProfileProvider>();
    final active = profiles.active;
    final ring = _focused && InputModeTracker.isKeyboardMode(context);
    final button = Tooltip(
      message: t.profiles.sectionTitle,
      child: Semantics(
        button: true,
        label: active?.displayName,
        onTap: open,
        excludeSemantics: true,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: open,
            child: SizedBox.square(
              dimension: 48,
              child: Center(
                child: AnimatedContainer(
                  duration: tk.normal,
                  curve: Curves.easeOut,
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      width: 2,
                      color: ring || _hovered || _open ? tk.text : tk.text.withValues(alpha: 0.22),
                    ),
                  ),
                  child: ProfileAvatar(
                    key: _picture,
                    profile: active,
                    size: ProfileMenuButton.pictureSize,
                    decodeSize: _ProfileCardState.pictureSize,
                    showLockBadge: false,
                    avatarUrl: active == null ? null : profiles.avatarUrlFor(active.id),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final node = widget.focusNode;
    if (node == null) return button;
    return Focus(
      focusNode: node,
      onFocusChange: (value) => setState(() => _focused = value),
      onKeyEvent: _handleKey,
      child: button,
    );
  }
}

class _ProfileCardRoute extends PopupRoute<_Choice> {
  _ProfileCardRoute({
    required this.anchor,
    required this.showYearReview,
    required this.onComputer,
    required this.still,
    required this.barrierLabel,
  });

  final Rect anchor;
  final bool showYearReview;
  final bool onComputer;

  /// No animation, as the system asks for.
  final bool still;

  @override
  final String barrierLabel;

  @override
  bool get barrierDismissible => true;

  @override
  Color get barrierColor => Colors.black.withValues(alpha: 0.6);

  @override
  Duration get transitionDuration => still ? Duration.zero : const Duration(milliseconds: 440);

  @override
  Duration get reverseTransitionDuration => still ? Duration.zero : const Duration(milliseconds: 260);

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> _) =>
      _ProfileCard(animation: animation, anchor: anchor, showYearReview: showYearReview, onComputer: onComputer);
}

class _ProfileCard extends StatefulWidget {
  const _ProfileCard({
    required this.animation,
    required this.anchor,
    required this.showYearReview,
    required this.onComputer,
  });

  final Animation<double> animation;

  /// The picture the card grows out of, on the screen.
  final Rect anchor;
  final bool showYearReview;
  final bool onComputer;

  @override
  State<_ProfileCard> createState() => _ProfileCardState();
}

class _ProfileCardState extends State<_ProfileCard> with SingleTickerProviderStateMixin {
  static const double pictureSize = 104;
  static const double _width = 400;
  static const double _padding = 20;
  static const double _radius = 28;

  /// From the main picture to the ring that turns around it during a switch.
  static const double _waitingRing = 7;

  /// Between the card and the edges of the window.
  static const double _margin = 8;

  /// How far the card reaches past the picture it grows out of.
  static const double _overhang = 12;

  final _content = GlobalKey();
  final _scroll = ScrollController();
  final _cancelLogout = FocusNode(debugLabel: 'ProfileCard:CancelLogout');
  final _logout = FocusNode(debugLabel: 'ProfileCard:Logout');

  /// Carries the picture of the profile that was picked to the main place.
  late final AnimationController _swap = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  late final Animation<double> _swapCurve = _swap.drive(CurveTween(curve: Curves.easeInOutCubicEmphasized));
  late final CurvedAnimation _growth = CurvedAnimation(
    parent: widget.animation,
    curve: const Cubic(0.2, 0, 0, 1),
    // Run backwards: quick to leave, soft to arrive.
    reverseCurve: Curves.easeInCubic,
  );

  /// The people on the card. Kept while a switch is under way, which reorders
  /// them behind it.
  Profile? _active;
  List<Profile> _others = const [];

  Profile? _arriving;
  Rect _arrivingFrom = Rect.zero;
  bool _confirmingLogout = false;

  @override
  void dispose() {
    _growth.dispose();
    _swap.dispose();
    _scroll.dispose();
    _cancelLogout.dispose();
    _logout.dispose();
    super.dispose();
  }

  void _choose(_Choice choice) {
    if (_arriving == null && (ModalRoute.of(context)?.isCurrent ?? false)) Navigator.of(context).pop(choice);
  }

  Future<void> _switchTo(Profile profile, BuildContext face) async {
    final from = face.findRenderObject();
    final content = _content.currentContext?.findRenderObject();
    if (_arriving != null || from is! RenderBox || content is! RenderBox) return;
    setState(() {
      _arriving = profile;
      _arrivingFrom = MatrixUtils.transformRect(from.getTransformTo(content), Offset.zero & from.size);
    });
    final route = ModalRoute.of(context);
    final navigator = Navigator.of(context);
    if (MediaQuery.disableAnimationsOf(context)) {
      _swap.value = 1;
    } else {
      // The switch rebuilds the pages behind, so the picture lands first.
      await _swap.forward();
      if (!mounted) return;
    }
    final switched = await switchProfileFromUi(context, profile);
    if (!mounted) return;
    if (switched) {
      // Only while the card is on top: the switch may have opened something.
      if (route != null && route.isCurrent) navigator.pop();
      return;
    }
    await _swap.reverse();
    if (!mounted) return;
    setState(() => _arriving = null);
    // Backing out of the PIN leaves the card open to pick someone else. Any
    // other failure has a message on the page, so the card makes way for it.
    if (!profile.isPinProtected && route != null && route.isCurrent) navigator.pop();
  }

  void _askLogout(bool asking) {
    setState(() => _confirmingLogout = asking);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      (asking ? _cancelLogout : _logout).requestFocus();
      if (asking && _scroll.hasClients) {
        unawaited(
          _scroll.animateTo(
            _scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
          ),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final profiles = context.watch<ActiveProfileProvider>();
    if (_arriving == null) {
      _active = profiles.active;
      _others = [
        for (final profile in profiles.profiles)
          if (profile.id != _active?.id) profile,
      ];
    }
    final tk = tokens(context);
    final screen = MediaQuery.sizeOf(context);
    final safe = MediaQuery.paddingOf(context);
    final width = math.min(_width, screen.width - 2 * _margin);
    final left = (widget.anchor.right + _overhang).clamp(width + _margin, screen.width - _margin) - width;
    // The window's own bar is part of the page on computers.
    final highest = WindowFrame.enabled ? 6.0 : safe.top + 4;
    final top = math.max(highest, widget.anchor.top - _overhang);
    final anchor = widget.anchor.shift(Offset(-left, -top));
    final shape = _CardShape(growth: _growth, anchor: anchor, radius: _radius);

    return PopScope(
      canPop: _arriving == null,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (_, event) {
          if (SelectKeyUpSuppressor.consumeIfSuppressed(event)) return KeyEventResult.handled;
          if (BackKeyUpSuppressor.consumeIfSuppressed(event)) return KeyEventResult.handled;
          if (!event.logicalKey.isBackKey) return KeyEventResult.ignored;
          return handleBackKeyAction(event, () => unawaited(Navigator.of(context).maybePop()));
        },
        child: Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              width: width,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: math.max(120, screen.height - top - math.max(safe.bottom, 0) - _margin),
                ),
                child: CustomPaint(
                  painter: _CardPainter(shape, fill: tk.surface),
                  foregroundPainter: _CardPainter(shape, rim: tk.text.withValues(alpha: 0.10)),
                  child: ClipRRect(
                    clipper: shape,
                    child: Material(
                      type: MaterialType.transparency,
                      child: SingleChildScrollView(
                        controller: _scroll,
                        child: _buildContent(context, profiles, width, anchor),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context, ActiveProfileProvider profiles, double width, Rect anchor) {
    final home = Rect.fromLTWH(width - _padding - pictureSize, _padding, pictureSize, pictureSize);
    final active = _active;
    final arriving = _arriving;
    Rect anchorNow() => anchor.translate(0, _scroll.hasClients ? _scroll.offset : 0);
    Widget pictureOf(Profile? profile) => ProfileAvatar(
      profile: profile,
      size: pictureSize,
      showLockBadge: false,
      avatarUrl: profile == null ? null : profiles.avatarUrlFor(profile.id),
    );

    return Stack(
      key: _content,
      children: [
        if (!DevicePerformance.isReduced)
          Positioned.fromRect(
            rect: home.inflate(pictureSize * 0.75),
            child: _Rise(
              growth: widget.animation,
              order: 0,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 420),
                child: _PictureLight(key: ValueKey((arriving ?? active)?.id), child: pictureOf(arriving ?? active)),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(_padding, _padding, _padding, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Rise(growth: widget.animation, order: 0, child: _buildName(context, arriving ?? active)),
              const SizedBox(height: 22),
              _Rise(growth: widget.animation, order: 1, child: _buildPeople(context, profiles, width - 2 * _padding)),
              const SizedBox(height: 20),
              _Rise(growth: widget.animation, order: 2, child: _buildPlaces(context)),
              const SizedBox(height: 10),
              _Rise(growth: widget.animation, order: 3, child: const LanguageChoice()),
              const SizedBox(height: 10),
              _Rise(growth: widget.animation, order: 4, child: _buildFoot(context)),
            ],
          ),
        ),
        // Not part of the column: it comes from the bar and goes back there.
        Positioned.fromRect(
          rect: home,
          child: _Flight(
            progress: _growth,
            from: anchorNow,
            to: home,
            child: FadeTransition(opacity: ReverseAnimation(_swapCurve), child: pictureOf(active)),
          ),
        ),
        if (arriving != null)
          Positioned.fromRect(
            rect: home,
            child: _Flight(
              progress: _growth,
              from: anchorNow,
              to: home,
              child: _Flight(progress: _swapCurve, from: () => _arrivingFrom, to: home, child: pictureOf(arriving)),
            ),
          ),
        if (arriving != null)
          Positioned.fromRect(
            rect: home.inflate(_waitingRing),
            child: _Flight(
              progress: _growth,
              from: () => anchorNow().inflate(_waitingRing * anchor.width / home.width),
              to: home.inflate(_waitingRing),
              child: FadeTransition(
                opacity: _swap.drive(CurveTween(curve: const Interval(0.75, 1))),
                child: CircularProgressIndicator(strokeWidth: 3, color: tokens(context).accent),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildName(BuildContext context, Profile? profile) {
    final tk = tokens(context);
    final hour = DateTime.now().hour;
    final greeting = hour >= 5 && hour < 12
        ? t.profiles.goodMorning
        : hour >= 12 && hour < 19
        ? t.profiles.goodAfternoon
        : t.profiles.goodEvening;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: pictureSize),
      child: Padding(
        padding: const EdgeInsets.only(right: pictureSize + 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              greeting,
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: tk.textMuted),
            ),
            const SizedBox(height: 2),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 420),
              // One name leaves before the other comes.
              switchInCurve: const Interval(0.5, 1),
              switchOutCurve: const Interval(0.5, 1),
              layoutBuilder: (current, previous) =>
                  Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
              child: Text(
                profile?.displayName ?? t.profiles.sectionTitle,
                key: ValueKey(profile?.id),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 30,
                  height: 1.12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.7,
                  color: tk.text,
                ),
              ),
            ),
            if (_active?.isLocal ?? false) ...[
              const SizedBox(height: 12),
              FocusableButton(
                useBackgroundFocus: true,
                onPressed: () => _choose(_Choice.edit),
                child: GlassButton(
                  size: 34,
                  onPressed: () => _choose(_Choice.edit),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const AppIcon(Symbols.edit_rounded),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          t.profiles.editProfile,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPeople(BuildContext context, ActiveProfileProvider profiles, double width) {
    final tk = tokens(context);
    // As many as fit, spread over the whole width. The first and last picture
    // end where the text does, although their cells are wider.
    const bleed = (_Face.cellWidth - _Face.pictureSize) / 2;
    final room = width + 2 * bleed;
    final perRow = math.max(2, room ~/ _Face.cellWidth);
    final spacing = math.max(0.0, (room - perRow * _Face.cellWidth) / (perRow - 1) - 0.01);
    final arriving = _arriving;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                t.profiles.whoIsWatching,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: tk.text),
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: width / 2),
              child: _Quiet(
                label: t.profiles.manage,
                meaning: t.profiles.manageProfiles,
                icon: Symbols.chevron_right_rounded,
                iconLast: true,
                onTap: () => _choose(_Choice.manage),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_others.isEmpty)
          _AddFirst(autofocus: true, onTap: () => _choose(_Choice.add))
        else
          // Wider than the text by the bleed on either side.
          OverflowBox(
            fit: OverflowBoxFit.deferToChild,
            minWidth: room,
            maxWidth: room,
            child: Wrap(
              spacing: spacing,
              runSpacing: 12,
              children: [
                for (final (index, profile) in _others.indexed)
                  AnimatedOpacity(
                    duration: tk.normal,
                    opacity: arriving == null || arriving.id == profile.id ? 1 : 0.35,
                    child: _Face(
                      label: profile.displayName,
                      autofocus: index == 0,
                      away: arriving?.id == profile.id,
                      onTap: (face) => unawaited(_switchTo(profile, face)),
                      child: ProfileAvatar(
                        profile: profile,
                        size: _Face.pictureSize,
                        decodeSize: pictureSize,
                        avatarUrl: profiles.avatarUrlFor(profile.id),
                      ),
                    ),
                  ),
                AnimatedOpacity(
                  duration: tk.normal,
                  opacity: arriving == null ? 1 : 0.35,
                  child: _Face(
                    label: t.profiles.add,
                    onTap: (_) => _choose(_Choice.add),
                    child: const _AddPicture(size: _Face.pictureSize),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildPlaces(BuildContext context) {
    return Row(
      children: [
        if (widget.showYearReview) ...[
          Expanded(
            child: _Tile(
              icon: Symbols.auto_awesome_rounded,
              label: t.yearReview.title,
              lead: true,
              turn: 0.08,
              onTap: () => _choose(_Choice.yearReview),
            ),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: _Tile(
            icon: Symbols.settings_rounded,
            label: t.common.settings,
            turn: 0.17,
            onTap: () => _choose(_Choice.settings),
          ),
        ),
      ],
    );
  }

  Widget _buildActions(BuildContext context) {
    void askLogout() => _askLogout(true);
    if (!widget.onComputer) {
      return Center(
        child: _Quiet(label: t.common.logout, icon: Symbols.logout_rounded, focusNode: _logout, onTap: askLogout),
      );
    }
    final fullscreen = FullscreenStateManager().isFullscreen;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _Action(
            icon: Symbols.phone_android_rounded,
            label: t.profiles.phoneRemote,
            onTap: () => _choose(_Choice.remote),
          ),
        ),
        Expanded(
          child: _Action(
            icon: Symbols.refresh_rounded,
            label: t.common.refresh,
            turn: 0.5,
            onTap: () => _choose(_Choice.refresh),
          ),
        ),
        Expanded(
          child: _Action(
            icon: fullscreen ? Symbols.fullscreen_exit_rounded : Symbols.fullscreen_rounded,
            label: fullscreen ? t.common.exitFullscreen : t.common.fullscreen,
            onTap: () => _choose(_Choice.fullscreen),
          ),
        ),
        Expanded(
          child: _Action(icon: Symbols.logout_rounded, label: t.common.logout, focusNode: _logout, onTap: askLogout),
        ),
      ],
    );
  }

  /// The small actions, or the question that takes their place.
  Widget _buildFoot(BuildContext context) {
    final tk = tokens(context);
    return AnimatedSize(
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : tk.normal,
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: !_confirmingLogout
          ? _buildActions(context)
          : Padding(
              padding: const EdgeInsets.fromLTRB(0, 10, 0, 6),
              child: Column(
                children: [
                  Text(
                    t.messages.logoutConfirm,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, color: tk.text),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FocusableButton(
                          useBackgroundFocus: true,
                          focusNode: _cancelLogout,
                          onPressed: () => _askLogout(false),
                          child: GlassButton(
                            size: 44,
                            expand: true,
                            onPressed: () => _askLogout(false),
                            child: Text(t.common.cancel),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FocusableButton(
                          useBackgroundFocus: true,
                          onPressed: () => _choose(_Choice.logout),
                          child: GlassButton(
                            size: 44,
                            expand: true,
                            onPressed: () => _choose(_Choice.logout),
                            child: Text(t.common.logout, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
    );
  }
}

/// The card while it grows: from the round picture to its full size.
class _CardShape extends CustomClipper<RRect> {
  const _CardShape({required this.growth, required this.anchor, required this.radius}) : super(reclip: growth);

  final Animation<double> growth;
  final Rect anchor;
  final double radius;

  @override
  RRect getClip(Size size) => RRect.lerp(
    RRect.fromRectAndRadius(anchor, Radius.circular(anchor.height / 2)),
    RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
    growth.value,
  )!;

  @override
  bool shouldReclip(_CardShape old) => old.anchor != anchor || old.growth != growth || old.radius != radius;
}

/// Paints [shape]: its body and shadow with a [fill], its edge with a [rim].
class _CardPainter extends CustomPainter {
  _CardPainter(this.shape, {this.fill, this.rim}) : super(repaint: shape.growth);

  final _CardShape shape;
  final Color? fill;
  final Color? rim;

  @override
  void paint(Canvas canvas, Size size) {
    final body = shape.getClip(size);
    if (fill case final fill?) {
      canvas
        ..drawRRect(
          body.shift(const Offset(0, 14)),
          Paint()
            ..color = Colors.black.withValues(alpha: 0.5 * shape.growth.value)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 26),
        )
        ..drawRRect(body, Paint()..color = fill);
    }
    if (rim case final rim?) {
      canvas.drawRRect(
        body.deflate(0.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..color = rim,
      );
    }
  }

  @override
  bool shouldRepaint(_CardPainter old) =>
      old.shape.anchor != shape.anchor || old.shape.growth != shape.growth || old.fill != fill || old.rim != rim;
}

/// Shows [child], laid out at [to], on its way there from [from].
class _Flight extends StatelessWidget {
  const _Flight({required this.progress, required this.from, required this.to, required this.child});

  final Animation<double> progress;
  final ValueGetter<Rect> from;
  final Rect to;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: progress,
      child: child,
      builder: (context, child) {
        final now = Rect.lerp(from(), to, progress.value)!;
        return Transform(
          transform: Matrix4.identity()
            ..translateByDouble(now.left - to.left, now.top - to.top, 0, 1)
            ..scaleByDouble(now.width / to.width, now.height / to.height, 1, 1),
          child: child,
        );
      },
    );
  }
}

/// Brings a part of the card in just after the one above it.
class _Rise extends StatelessWidget {
  const _Rise({required this.growth, required this.order, required this.child});

  final Animation<double> growth;
  final int order;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final start = 0.12 + order * 0.09;
    final own = growth.drive(CurveTween(curve: Interval(start, start + 0.5, curve: Curves.easeOutCubic)));
    return FadeTransition(
      opacity: own,
      child: AnimatedBuilder(
        animation: own,
        child: child,
        builder: (context, child) => Transform.translate(offset: Offset(0, 14 * (1 - own.value)), child: child),
      ),
    );
  }
}

/// The colours of a picture thrown on the card around it.
class _PictureLight extends StatelessWidget {
  const _PictureLight({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: Opacity(
            opacity: 0.5,
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 34, sigmaY: 34, tileMode: TileMode.decal),
              child: Center(child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// Another profile, or the way to a new one.
class _Face extends StatefulWidget {
  const _Face({
    required this.label,
    required this.onTap,
    required this.child,
    this.autofocus = false,
    this.away = false,
  });

  static const double pictureSize = 56;
  static const double cellWidth = 68;
  static const double _ring = 2.5;
  static const double _gap = 3;

  final String label;

  /// Takes the context of the picture itself, which may be about to move.
  final ValueChanged<BuildContext> onTap;
  final Widget child;
  final bool autofocus;

  /// The picture has gone up to the main place.
  final bool away;

  @override
  State<_Face> createState() => _FaceState();
}

class _FaceState extends State<_Face> {
  final _picture = GlobalKey();
  bool _hovered = false;
  bool _focused = false;

  void _press() => widget.onTap(_picture.currentContext ?? context);

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final lit = _hovered || (_focused && InputModeTracker.isKeyboardMode(context));
    return FocusableWrapper(
      autofocus: widget.autofocus,
      disableScale: true,
      // The ring below shows the focus.
      delegateFocusBorder: true,
      descendantsAreFocusable: false,
      semanticLabel: widget.label,
      onSelect: _press,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _press,
          child: SizedBox(
            width: _Face.cellWidth,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedScale(
                  scale: lit ? 1.06 : 1,
                  duration: tk.normal,
                  curve: Curves.easeOutCubic,
                  child: AnimatedContainer(
                    duration: tk.normal,
                    padding: const EdgeInsets.all(_Face._gap),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        width: _Face._ring,
                        color: tk.accent.withValues(alpha: lit && !widget.away ? 1 : 0),
                      ),
                    ),
                    child: Visibility.maintain(key: _picture, visible: !widget.away, child: widget.child),
                  ),
                ),
                const SizedBox(height: 4),
                AnimatedDefaultTextStyle(
                  duration: tk.normal,
                  style: DefaultTextStyle.of(
                    context,
                  ).style.copyWith(fontSize: 12.5, fontWeight: FontWeight.w600, color: lit ? tk.text : tk.textMuted),
                  child: Text(widget.label, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AddPicture extends StatelessWidget {
  const _AddPicture({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: tk.text.withValues(alpha: 0.06),
        border: Border.all(color: tk.text.withValues(alpha: 0.18), width: 1.5),
      ),
      child: AppIcon(Symbols.add_rounded, size: size * 0.42, color: tk.text.withValues(alpha: 0.8)),
    );
  }
}

/// A surface that brightens under the mouse and shows the keyboard's focus.
class _Pressable extends StatefulWidget {
  const _Pressable({
    required this.label,
    required this.onTap,
    required this.radius,
    required this.builder,
    this.autofocus = false,
    this.focusNode,
  });

  final String label;
  final VoidCallback onTap;
  final double radius;
  final Widget Function(BuildContext context, bool lit) builder;
  final bool autofocus;
  final FocusNode? focusNode;

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final lit = _hovered || (_focused && InputModeTracker.isKeyboardMode(context));
    return FocusableWrapper(
      autofocus: widget.autofocus,
      focusNode: widget.focusNode,
      disableScale: true,
      delegateFocusBorder: true,
      descendantsAreFocusable: false,
      semanticLabel: widget.label,
      onSelect: widget.onTap,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: CardFocusBorder(borderRadius: widget.radius, child: widget.builder(context, lit)),
        ),
      ),
    );
  }
}

/// An icon that turns a little when pointed at, or grows where a turn would
/// not show.
class _LivelyIcon extends StatelessWidget {
  const _LivelyIcon(this.icon, {required this.lit, required this.turn, required this.size, required this.color});

  final IconData icon;
  final bool lit;

  /// In full turns.
  final double turn;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final duration = tokens(context).expressive;
    return AnimatedRotation(
      turns: lit ? turn : 0,
      duration: duration,
      curve: Curves.easeOutBack,
      child: AnimatedScale(
        scale: lit && turn == 0 ? 1.16 : 1,
        duration: duration,
        curve: Curves.easeOutBack,
        child: AppIcon(icon, size: size, color: color),
      ),
    );
  }
}

/// A page the card leads to.
class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.label, required this.onTap, required this.turn, this.lead = false});

  static const double _radius = 22;

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final double turn;

  /// The one with the theme's own fill.
  final bool lead;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final ink = lead ? tk.onAurora : tk.text;
    return _Pressable(
      label: label,
      onTap: onTap,
      radius: _radius,
      builder: (context, lit) => AnimatedContainer(
        duration: tk.normal,
        padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(_radius),
          gradient: lead ? tk.aurora : null,
          color: lead ? null : tk.text.withValues(alpha: lit ? 0.12 : 0.055),
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(_radius),
          color: ink.withValues(alpha: lead && lit ? 0.08 : 0),
          border: lead ? tk.auroraRim : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _LivelyIcon(icon, lit: lit, turn: turn, size: 26, color: ink),
            const SizedBox(height: 22),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: ink),
            ),
          ],
        ),
      ),
    );
  }
}

/// Something the card does on the spot.
class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.label, required this.onTap, this.turn = 0, this.focusNode});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final double turn;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return _Pressable(
      label: label,
      onTap: onTap,
      focusNode: focusNode,
      radius: 18,
      builder: (context, lit) => AnimatedContainer(
        duration: tk.normal,
        padding: const EdgeInsets.fromLTRB(4, 11, 4, 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          color: tk.text.withValues(alpha: lit ? 0.08 : 0),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _LivelyIcon(icon, lit: lit, turn: turn, size: 22, color: lit ? tk.text : tk.text.withValues(alpha: 0.8)),
            const SizedBox(height: 7),
            Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                height: 1.2,
                fontWeight: FontWeight.w600,
                color: lit ? tk.text : tk.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// In place of the other faces while there are none.
class _AddFirst extends StatelessWidget {
  const _AddFirst({required this.onTap, this.autofocus = false});

  final VoidCallback onTap;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return _Pressable(
      label: t.profiles.addProfile,
      onTap: onTap,
      autofocus: autofocus,
      radius: 22,
      builder: (context, lit) => AnimatedContainer(
        duration: tk.normal,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          color: tk.text.withValues(alpha: lit ? 0.12 : 0.055),
        ),
        child: Row(
          children: [
            const _AddPicture(size: 48),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    t.profiles.addProfile,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: tk.text),
                  ),
                  const SizedBox(height: 2),
                  Text(t.profiles.createHint, style: TextStyle(fontSize: 12.5, height: 1.3, color: tk.textMuted)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A line of text to press, for what should not draw the eye.
class _Quiet extends StatelessWidget {
  const _Quiet({
    required this.label,
    required this.icon,
    required this.onTap,
    this.meaning,
    this.iconLast = false,
    this.focusNode,
  });

  final String label;

  /// Read aloud where [label] alone would not say enough.
  final String? meaning;
  final IconData icon;
  final VoidCallback onTap;
  final bool iconLast;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return _Pressable(
      label: meaning ?? label,
      onTap: onTap,
      focusNode: focusNode,
      radius: 18,
      builder: (context, lit) {
        final ink = lit ? tk.text : tk.textMuted;
        final mark = AppIcon(icon, size: 18, color: ink);
        return Padding(
          padding: EdgeInsets.fromLTRB(iconLast ? 8 : 14, 10, iconLast ? 0 : 14, 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!iconLast) ...[mark, const SizedBox(width: 8)],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: ink),
                ),
              ),
              if (iconLast) ...[const SizedBox(width: 2), mark],
            ],
          ),
        );
      },
    );
  }
}
