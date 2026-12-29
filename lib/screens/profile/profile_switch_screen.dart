import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_button.dart';
import '../../focus/focusable_wrapper.dart';
import '../../focus/input_mode_tracker.dart';
import '../../focus/key_event_utils.dart';
import '../../i18n/strings.g.dart';
import '../../mixins/mounted_set_state_mixin.dart';
import '../../profiles/active_profile_provider.dart';
import '../../profiles/profile.dart';
import '../../profiles/profile_activation.dart';
import '../../profiles/profile_avatar.dart';
import '../../services/app_exit_service.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/navigation_transitions.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/language_switch.dart';
import 'pin_screen.dart';
import 'profile_editor_screen.dart';
import 'viewer_accounts.dart';

/// "Who's watching?": every profile on the device as a picture, one to add
/// another, and a manage mode in which a picture opens its editor instead.
class ProfileSwitchScreen extends StatefulWidget {
  /// Asks before the app opens: leaving without choosing leaves the app.
  final bool requireSelection;

  const ProfileSwitchScreen({super.key, this.requireSelection = false});

  @override
  State<ProfileSwitchScreen> createState() => _ProfileSwitchScreenState();
}

class _ProfileSwitchScreenState extends State<ProfileSwitchScreen> with MountedSetStateMixin {
  final Map<String, FocusNode> _focusNodes = {};
  bool _allowPop = false;
  bool _managing = false;

  /// Profile being opened; the others step back meanwhile.
  String? _opening;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(syncViewerProfiles(context));
    });
  }

  @override
  void dispose() {
    for (final node in _focusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  FocusNode _focusNode(String id) => _focusNodes.putIfAbsent(id, () => FocusNode(debugLabel: 'ProfileTile:$id'));

  void _leave() {
    if (widget.requireSelection) {
      unawaited(AppExitService.requestExit());
    } else {
      Navigator.of(context).maybePop();
    }
  }

  /// Editing a protected profile takes its PIN, or the picker would be a way
  /// around it. The active one gave it when it was opened, which on the way
  /// into the app has not happened yet.
  Future<Profile?> _unlockForEditing(Profile profile) async {
    if (!profile.isLocal || !profile.isPinProtected) return profile;
    if (!widget.requireSelection && profile.id == context.read<ActiveProfileProvider>().activeId) return profile;
    return (await unlockProfile(context, profile))?.profile;
  }

  Future<void> _edit(Profile profile) async {
    final unlocked = await _unlockForEditing(profile);
    if (unlocked == null || !mounted) return;
    await Navigator.of(context).push(fadeRoute(ProfileEditorScreen(profile: unlocked)));
  }

  Future<void> _add() async {
    await Navigator.of(context).push(fadeRoute(const ProfileEditorScreen()));
  }

  Future<void> _open(Profile profile) async {
    if (_opening != null) return;
    final isActive = profile.id == context.read<ActiveProfileProvider>().activeId;
    if (isActive && !widget.requireSelection) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _opening = profile.id);
    try {
      final route = ModalRoute.of(context);
      final navigator = Navigator.of(context, rootNavigator: true);
      final switched = await switchProfileFromUi(context, profile);
      if (!mounted || !switched) return;
      if (widget.requireSelection) setState(() => _allowPop = true);
      // Pop only while this is the top route: a blind pop after the
      // unbounded switch could answer a dialog that came up meanwhile.
      if (route != null && route.isCurrent) navigator.pop(true);
    } finally {
      setStateIfMounted(() => _opening = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ActiveProfileProvider>();
    final profiles = provider.profiles;
    _pruneFocusNodes({for (final profile in profiles) profile.id, _addId});
    final tk = tokens(context);
    final size = MediaQuery.sizeOf(context);
    final compact = size.width < 600;
    final avatarSize = compact ? 104.0 : (size.shortestSide * 0.19).clamp(116.0, 168.0);
    final busy = _opening != null;

    return PopScope(
      canPop: !busy && (!widget.requireSelection || _allowPop),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !busy && widget.requireSelection) _leave();
      },
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) => handleBackKeyNavigation(context, event),
        child: Scaffold(
          body: AuroraBackground(
            child: Stack(
              fit: StackFit.expand,
              children: [
                SafeArea(
                  child: Stack(
                    children: [
                      if (!provider.isInitialized)
                        const Center(child: CircularProgressIndicator())
                      else
                        Center(
                          child: SingleChildScrollView(
                            padding: EdgeInsets.symmetric(horizontal: compact ? 20 : 48, vertical: 32),
                            child: Column(
                              mainAxisSize: .min,
                              children: [
                                SvgPicture.asset(
                                  'assets/lgscobra.svg',
                                  height: compact ? 40 : 48,
                                  excludeFromSemantics: true,
                                ),
                                SizedBox(height: compact ? 20 : 26),
                                Text(
                                  _managing ? t.profiles.manageProfiles : t.profiles.whoIsWatching,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: compact ? 28 : 42,
                                    fontWeight: .w700,
                                    letterSpacing: -0.8,
                                    color: tk.text,
                                  ),
                                ),
                                SizedBox(height: compact ? 32 : 48),
                                ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 1080),
                                  child: Wrap(
                                    alignment: WrapAlignment.center,
                                    spacing: compact ? 20 : 34,
                                    runSpacing: compact ? 24 : 34,
                                    children: [
                                      for (final (index, profile) in profiles.indexed)
                                        _Entrance(
                                          key: ValueKey(profile.id),
                                          index: index,
                                          child: _ProfileTile(
                                            size: avatarSize,
                                            label: profile.displayName,
                                            focusNode: _focusNode(profile.id),
                                            autofocus: index == 0,
                                            active: !widget.requireSelection && profile.id == provider.activeId,
                                            opening: _opening == profile.id,
                                            faded: busy && _opening != profile.id,
                                            onSelect: busy ? null : () => _managing ? _edit(profile) : _open(profile),
                                            onLongPress: busy ? null : () => _edit(profile),
                                            badge: _managing ? Symbols.edit_rounded : null,
                                            child: ProfileAvatar(
                                              profile: profile,
                                              size: avatarSize,
                                              avatarUrl: provider.avatarUrlFor(profile.id),
                                              showLockBadge: !_managing,
                                            ),
                                          ),
                                        ),
                                      _Entrance(
                                        key: const ValueKey(_addId),
                                        index: profiles.length,
                                        child: _ProfileTile(
                                          size: avatarSize,
                                          label: t.profiles.addProfile,
                                          focusNode: _focusNode(_addId),
                                          faded: busy,
                                          onSelect: busy ? null : _add,
                                          child: _AddPicture(size: avatarSize),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                SizedBox(height: compact ? 36 : 56),
                                AnimatedOpacity(
                                  opacity: busy ? 0 : 1,
                                  duration: tk.normal,
                                  child: FocusableButton(
                                    useBackgroundFocus: true,
                                    onPressed: busy ? null : () => setState(() => _managing = !_managing),
                                    child: GlassButton(
                                      onPressed: busy ? null : () => setState(() => _managing = !_managing),
                                      size: 44,
                                      child: Text(_managing ? t.profiles.done : t.profiles.manageProfiles),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (!widget.requireSelection)
                        Positioned(
                          top: 12,
                          left: 12,
                          child: FocusableButton(
                            useBackgroundFocus: true,
                            onPressed: busy ? null : _leave,
                            child: GlassButton(
                              onPressed: busy ? null : _leave,
                              size: 44,
                              round: true,
                              tooltip: t.common.back,
                              child: const AppIcon(Symbols.arrow_back_rounded, fill: 1),
                            ),
                          ),
                        ),
                      // Beside the back button; without one it has the corner.
                      if (!widget.requireSelection)
                        const Positioned(
                          top: 12 + (44 - LanguageSwitch.height) / 2,
                          left: 12 + 44 + 14,
                          child: LanguageSwitch(),
                        ),
                    ],
                  ),
                ),
                if (widget.requireSelection) const LanguageSwitchCorner(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static const _addId = 'add-profile';

  /// Drops nodes of profiles that are gone, after the frame: disposing the
  /// focused one during a build leaves D-pad devices without focus.
  void _pruneFocusNodes(Set<String> ids) {
    final gone = _focusNodes.keys.where((id) => !ids.contains(id)).toList();
    if (gone.isEmpty) return;
    final nodes = [for (final id in gone) _focusNodes.remove(id)!];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final node in nodes) {
        node.dispose();
      }
    });
  }
}

class _ProfileTile extends StatefulWidget {
  const _ProfileTile({
    required this.size,
    required this.label,
    required this.focusNode,
    required this.onSelect,
    required this.child,
    this.onLongPress,
    this.autofocus = false,
    this.active = false,
    this.opening = false,
    this.faded = false,
    this.badge,
  });

  final double size;
  final String label;
  final FocusNode focusNode;
  final VoidCallback? onSelect;
  final VoidCallback? onLongPress;
  final bool autofocus;
  final bool active;
  final bool opening;
  final bool faded;
  final IconData? badge;
  final Widget child;

  @override
  State<_ProfileTile> createState() => _ProfileTileState();
}

class _ProfileTileState extends State<_ProfileTile> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final lit = _hovered || (_focused && InputModeTracker.isKeyboardMode(context));
    final animated = !MediaQuery.disableAnimationsOf(context);
    final duration = animated ? const Duration(milliseconds: 220) : Duration.zero;
    const ring = 4.0;
    const gap = 5.0;
    final outer = widget.size + 2 * (ring + gap);
    return FocusableWrapper(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      disableScale: true,
      // The ring below is the focus indicator.
      focusColor: Colors.transparent,
      borderRadius: outer / 2,
      descendantsAreFocusable: false,
      semanticLabel: widget.label,
      enableLongPress: widget.onLongPress != null,
      onLongPress: widget.onLongPress,
      onSelect: widget.onSelect,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: MouseRegion(
        cursor: widget.onSelect == null ? MouseCursor.defer : SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onSelect,
          onLongPress: widget.onLongPress,
          child: AnimatedOpacity(
            opacity: widget.faded ? 0.18 : 1,
            duration: duration,
            child: SizedBox(
              width: outer,
              child: Column(
                mainAxisSize: .min,
                children: [
                  AnimatedScale(
                    scale: widget.opening ? 1.08 : (lit ? 1.05 : 1),
                    duration: duration,
                    curve: Curves.easeOutCubic,
                    child: SizedBox.square(
                      dimension: outer,
                      child: Stack(
                        alignment: Alignment.center,
                        clipBehavior: Clip.none,
                        children: [
                          if (widget.opening)
                            SizedBox.square(
                              dimension: outer - ring,
                              child: CircularProgressIndicator(strokeWidth: ring, color: tk.accent),
                            )
                          else
                            AnimatedContainer(
                              duration: duration,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  width: ring,
                                  color: lit
                                      ? tk.accent
                                      : widget.active
                                      ? tk.accent.withValues(alpha: 0.45)
                                      : Colors.transparent,
                                ),
                              ),
                              child: SizedBox.square(dimension: outer),
                            ),
                          widget.child,
                          if (widget.badge case final badge?)
                            DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.black.withValues(alpha: 0.62),
                              ),
                              child: SizedBox.square(
                                dimension: widget.size,
                                child: AppIcon(badge, fill: 1, size: widget.size * 0.28, color: Colors.white),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  AnimatedDefaultTextStyle(
                    duration: duration,
                    style: DefaultTextStyle.of(context).style.copyWith(
                      fontSize: widget.size < 110 ? 15 : 17,
                      fontWeight: lit ? FontWeight.w700 : FontWeight.w500,
                      color: lit || widget.active || widget.opening ? tk.text : tk.textMuted,
                    ),
                    child: Text(widget.label, maxLines: 2, overflow: .ellipsis, textAlign: TextAlign.center),
                  ),
                ],
              ),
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
        border: Border.all(color: tk.text.withValues(alpha: 0.16), width: 1.5),
      ),
      child: AppIcon(Symbols.add_rounded, fill: 1, size: size * 0.4, color: tk.textMuted),
    );
  }
}

/// Brings each picture in just after the one before it.
class _Entrance extends StatefulWidget {
  const _Entrance({super.key, required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  State<_Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<_Entrance> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  late final Animation<double> _curve = CurvedAnimation(parent: _controller, curve: Easing.emphasizedDecelerate);
  Timer? _delay;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _delay ??= Timer(Duration(milliseconds: 55 * widget.index.clamp(0, 8)), () {
        if (mounted) unawaited(_controller.forward());
      });
    }
  }

  @override
  void dispose() {
    _delay?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _curve,
      child: ScaleTransition(scale: Tween(begin: 0.86, end: 1.0).animate(_curve), child: widget.child),
    );
  }
}
