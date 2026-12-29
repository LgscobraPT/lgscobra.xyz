import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../alerts/new_episodes_mark.dart';
import '../focus/input_mode_tracker.dart';
import '../i18n/server_names.dart';
import '../i18n/strings.g.dart';
import '../media/media_library.dart';
import '../navigation/main_navigation_focus.dart';
import '../navigation/navigation_tabs.dart';
import '../profiles/active_profile_provider.dart';
import '../profiles/profile_activation.dart';
import '../profiles/profile_avatar.dart';
import '../providers/hidden_libraries_provider.dart';
import '../providers/libraries_provider.dart';
import '../screens/companion_remote/mobile_remote_screen.dart';
import '../screens/profile/profile_switch_screen.dart';
import '../screens/profile/profile_teardown.dart';
import '../screens/year_review/year_review_screen.dart';
import '../services/fullscreen_state_manager.dart';
import '../theme/aurora.dart';
import '../theme/mono_tokens.dart';
import '../utils/content_utils.dart';
import '../utils/desktop_window_padding.dart';
import '../utils/dialogs.dart';
import '../utils/platform_detector.dart';
import '../watch_together/watch_together.dart';
import 'app_icon.dart';
import 'app_menu.dart';
import 'companion_remote/remote_session_dialog.dart';
import 'language_switch.dart';
import 'window_frame.dart';

/// Desktop navigation: one bar across the top that is also the window's title
/// bar. Libraries sit in it directly, so a movie library is one click away.
class TopNavigationBar extends StatefulWidget {
  const TopNavigationBar({
    super.key,
    required this.tabs,
    required this.selectedTab,
    required this.selectedLibraryKey,
    required this.scrolled,
    required this.onDestinationSelected,
    required this.onLibrarySelected,
    required this.onNavigateToContent,
    required this.onRefresh,
    this.isOffline = false,
    this.isReconnecting = false,
    this.onReconnect,
  });

  static const double height = 68;

  /// Libraries named in the bar; the rest move to its menu.
  static const int maxInlineLibraries = 4;

  final List<NavigationTab> tabs;
  final NavigationTabId selectedTab;
  final String? selectedLibraryKey;

  /// Whether the page below has moved from its top, which fills the bar in.
  final ValueListenable<bool> scrolled;
  final ValueChanged<NavigationTabId> onDestinationSelected;
  final ValueChanged<String> onLibrarySelected;
  final VoidCallback onNavigateToContent;
  final VoidCallback onRefresh;
  final bool isOffline;
  final bool isReconnecting;
  final VoidCallback? onReconnect;

  @override
  State<TopNavigationBar> createState() => TopNavigationBarState();
}

class _NavEntry {
  const _NavEntry({
    required this.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.tab,
  });

  final String key;
  final String label;

  /// Shown where the entry stands in the menu instead of in the bar.
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final NavigationTabId? tab;
}

class TopNavigationBarState extends State<TopNavigationBar> implements MainNavigationFocus {
  static const _home = 'tab:discover';
  static const _more = 'more';
  static const _language = 'language';

  /// Below this width the logo gives its place to the language switch.
  static const double _logoWidth = 620;

  final Map<String, FocusNode> _nodes = {};
  final Map<String, GlobalKey> _itemKeys = {};
  final GlobalKey _stripKey = GlobalKey();
  final GlobalKey<AppMenuButtonState<String>> _moreKey = GlobalKey();
  final GlobalKey<AppMenuButtonState<String>> _userKey = GlobalKey();
  List<String> _order = const [];
  String? _selectedKey;
  Rect? _indicator;
  bool _switchingProfile = false;

  FocusNode _node(String key) => _nodes.putIfAbsent(key, () => FocusNode(debugLabel: 'top_nav_$key'));

  @override
  void dispose() {
    for (final node in _nodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  String? get lastFocusedKey => null;

  @override
  void focusActiveItem({String? targetKey}) {
    final wanted = targetKey ?? _selectedKey ?? _home;
    _node(_order.contains(wanted) || !_order.contains(_more) ? wanted : _more).requestFocus();
  }

  @override
  void focusHomeItem() => _node(_order.firstWhere((key) => key != _language, orElse: () => _home)).requestFocus();

  @override
  void reloadLibraries() => unawaited(context.read<LibrariesProvider>().refresh());

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      widget.onNavigateToContent();
      return KeyEventResult.handled;
    }
    final step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowRight => 1,
      LogicalKeyboardKey.arrowLeft => -1,
      _ => 0,
    };
    if (step == 0) return KeyEventResult.ignored;
    final current = _order.indexWhere((key) => _nodes[key]?.hasFocus ?? false);
    if (current < 0) return KeyEventResult.ignored;
    _node(_order[(current + step).clamp(0, _order.length - 1)]).requestFocus();
    return KeyEventResult.handled;
  }

  /// Places the selection pill under the selected label once it has a size.
  void _measureIndicator() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final strip = _stripKey.currentContext?.findRenderObject();
      final item = _itemKeys[_selectedKey]?.currentContext?.findRenderObject();
      Rect? rect;
      if (strip is RenderBox && item is RenderBox && item.hasSize) {
        rect = item.localToGlobal(Offset.zero, ancestor: strip) & item.size;
      }
      if (rect != _indicator) setState(() => _indicator = rect);
    });
  }

  Future<void> _handleUserMenu(String value) async {
    switch (value) {
      case 'manage_profiles':
        unawaited(
          Navigator.of(
            context,
            rootNavigator: true,
          ).push(MaterialPageRoute<void>(builder: (_) => const ProfileSwitchScreen())),
        );
      case 'year_review':
        unawaited(openYearReview(context));
      case 'settings':
        widget.onDestinationSelected(NavigationTabId.settings);
      case 'refresh':
        widget.onRefresh();
      case 'fullscreen':
        unawaited(FullscreenStateManager().toggleFullscreen());
      case 'remote':
        if (PlatformDetector.shouldActAsRemoteHost(context)) {
          unawaited(RemoteSessionDialog.show(context));
        } else {
          unawaited(Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const MobileRemoteScreen())));
        }
      case 'logout':
        final confirmed = await showConfirmDialog(
          context,
          title: t.common.logout,
          message: t.messages.logoutConfirm,
          confirmText: t.common.logout,
          isDestructive: true,
        );
        if (confirmed && mounted) await logoutAllProfiles(context);
      default:
        final id = value.substring('profile:'.length);
        final target = context.read<ActiveProfileProvider>().profiles.where((p) => p.id == id).firstOrNull;
        if (target == null || _switchingProfile) return;
        setState(() => _switchingProfile = true);
        try {
          await switchProfileFromUi(context, target);
        } finally {
          if (mounted) setState(() => _switchingProfile = false);
        }
    }
  }

  List<AppMenuEntry<String>> _userEntries(ActiveProfileProvider profiles) {
    final others = profiles.profiles.where((p) => p.id != profiles.active?.id).toList();
    final fullscreen = FullscreenStateManager().isFullscreen;
    return [
      for (final p in others)
        AppMenuItem<String>(
          value: 'profile:${p.id}',
          leading: ProfileAvatar(profile: p, size: 24, avatarUrl: profiles.avatarUrlFor(p.id)),
          label: p.displayName,
        ),
      if (others.isNotEmpty) const AppMenuDivider(),
      AppMenuItem<String>(value: 'manage_profiles', icon: Symbols.group_rounded, label: t.profiles.sectionTitle),
      if (!widget.isOffline)
        AppMenuItem<String>(value: 'year_review', icon: Symbols.auto_awesome_rounded, label: t.yearReview.title),
      AppMenuItem<String>(value: 'settings', icon: Symbols.settings_rounded, label: t.common.settings),
      AppMenuItem<String>(value: 'remote', icon: Symbols.phone_android_rounded, label: t.companionRemote.title),
      AppMenuItem<String>(value: 'refresh', icon: Symbols.refresh_rounded, label: t.common.refresh),
      AppMenuItem<String>(
        value: 'fullscreen',
        icon: fullscreen ? Symbols.fullscreen_exit_rounded : Symbols.fullscreen_rounded,
        label: fullscreen ? t.common.exitFullscreen : t.common.fullscreen,
      ),
      const AppMenuDivider(),
      AppMenuItem<String>(value: 'logout', icon: Symbols.logout_rounded, label: t.common.logout),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final hidden = context.watch<HiddenLibrariesProvider>().hiddenLibraryKeys;
    final libraries = [
      for (final library in context.watch<LibrariesProvider>().libraries)
        if (!widget.isOffline && !hidden.contains(library.globalKey)) library,
    ];
    final profiles = context.watch<ActiveProfileProvider>();
    final watchTogether = context.watch<WatchTogetherProvider>();
    final tabIds = {for (final tab in widget.tabs) tab.id};

    // Libraries beyond the first few always live in the menu.
    const inlineLibraries = TopNavigationBar.maxInlineLibraries;
    _NavEntry libraryEntry(MediaLibrary library) => _NavEntry(
      key: 'library:${library.globalKey}',
      label: serverNameInAppLanguage(library.title),
      icon: ContentTypeHelper.getLibraryIcon(library.kind.id),
      selected: widget.selectedTab == NavigationTabId.libraries && widget.selectedLibraryKey == library.globalKey,
      onTap: () => widget.onLibrarySelected(library.globalKey),
    );
    final entries = <_NavEntry>[
      for (final tab in widget.tabs)
        if (tab.id == NavigationTabId.libraries)
          ...libraries.take(inlineLibraries).map(libraryEntry)
        else if (tab.id != NavigationTabId.search && tab.id != NavigationTabId.settings)
          _NavEntry(
            key: 'tab:${tab.id.name}',
            tab: tab.id,
            label: tab.getLabel(),
            icon: tab.icon,
            selected: widget.selectedTab == tab.id,
            onTap: () => widget.onDestinationSelected(tab.id),
          ),
    ];
    final menuOnly = libraries.skip(inlineLibraries).map(libraryEntry).toList();
    final trailingOrder = [
      if (widget.isOffline) 'reconnect',
      if (tabIds.contains(NavigationTabId.search)) 'search',
      if (!widget.isOffline) 'together',
      'user',
    ];

    final fullscreen = FullscreenStateManager().isFullscreen;
    final trailing = WindowFrame.enabled && !fullscreen ? WindowFrame.controlsWidth + 12 : 24.0;
    final roomy = MediaQuery.sizeOf(context).width >= _logoWidth;
    final leading = Platform.isMacOS
        ? DesktopWindowPadding.macOSLeftCurrent + 12
        : roomy
        ? 28.0
        : 8.0;

    return ValueListenableBuilder<bool>(
      valueListenable: widget.scrolled,
      builder: (context, scrolled, child) => AnimatedContainer(
        duration: tk.slow,
        height: TopNavigationBar.height,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              tk.bg.withValues(alpha: scrolled ? 0.98 : 0.72),
              tk.bg.withValues(alpha: scrolled ? 0.92 : 0),
            ],
          ),
          border: Border(
            bottom: BorderSide(color: tk.outline.withValues(alpha: scrolled ? tk.outline.a : 0)),
          ),
        ),
        child: child,
      ),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _handleKey,
        child: Padding(
          padding: EdgeInsets.only(left: leading, right: trailing),
          child: Row(
            children: [
              if (roomy) ...[
                SvgPicture.asset('assets/lgscobra.svg', height: 34, excludeFromSemantics: true),
                const SizedBox(width: 16),
              ],
              LanguageSwitch(focusNode: _node(_language)),
              SizedBox(width: roomy ? 16 : 4),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final shown = _countThatFit(
                      context,
                      entries,
                      constraints.maxWidth,
                      menuNeeded: menuOnly.isNotEmpty,
                    );
                    return _buildStrip(context, entries.take(shown).toList(), [
                      ...menuOnly,
                      ...entries.skip(shown),
                    ], trailingOrder);
                  },
                ),
              ),
              if (widget.isOffline)
                _NavIcon(
                  icon: widget.isReconnecting ? Symbols.sync_rounded : Symbols.wifi_rounded,
                  tooltip: t.common.reconnect,
                  focusNode: _node('reconnect'),
                  onTap: () {
                    if (!widget.isReconnecting) widget.onReconnect?.call();
                  },
                ),
              if (tabIds.contains(NavigationTabId.search))
                _NavIcon(
                  icon: Symbols.search_rounded,
                  tooltip: t.common.search,
                  selected: widget.selectedTab == NavigationTabId.search,
                  focusNode: _node('search'),
                  onTap: () => widget.onDestinationSelected(NavigationTabId.search),
                ),
              if (!widget.isOffline)
                _NavIcon(
                  icon: Symbols.group_rounded,
                  tooltip: t.watchTogether.title,
                  selected: watchTogether.isInSession,
                  focusNode: _node('together'),
                  onTap: () => unawaited(
                    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const WatchTogetherScreen())),
                  ),
                ),
              SizedBox(width: roomy ? 8 : 0),
              Focus(
                focusNode: _node('user'),
                onKeyEvent: (_, event) => _activate(event, () => _userKey.currentState?.showButtonMenu()),
                child: AppMenuButton<String>(
                  key: _userKey,
                  enabled: !_switchingProfile,
                  tooltip: t.profiles.sectionTitle,
                  anchorAlignment: AppMenuAnchorAlignment.end,
                  icon: ProfileAvatar(
                    profile: profiles.active,
                    size: 32,
                    avatarUrl: profiles.active == null ? null : profiles.avatarUrlFor(profiles.active!.id),
                  ),
                  entriesBuilder: (_) => _userEntries(profiles),
                  onSelected: (value) => unawaited(_handleUserMenu(value)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// How many of [entries] fit side by side in [width]. The rest go to the
  /// menu, which then needs its own room.
  int _countThatFit(BuildContext context, List<_NavEntry> entries, double width, {required bool menuNeeded}) {
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    final ends = <double>[];
    var end = 0.0;
    for (final entry in entries) {
      painter
        ..text = TextSpan(text: entry.label, style: _NavLabel.textStyle)
        ..layout();
      ends.add(end += painter.width.ceilToDouble() + _NavLabel.sidePadding);
    }
    painter.dispose();
    if (!menuNeeded && end <= width) return entries.length;
    return ends.where((end) => end <= width - _moreWidth).length;
  }

  static const double _moreWidth = 48;

  Widget _buildStrip(BuildContext context, List<_NavEntry> shown, List<_NavEntry> inMenu, List<String> trailingOrder) {
    final tk = tokens(context);
    _selectedKey = shown.where((entry) => entry.selected).firstOrNull?.key;
    if (_selectedKey == null && inMenu.any((entry) => entry.selected)) _selectedKey = _more;
    _order = [_language, for (final entry in shown) entry.key, if (inMenu.isNotEmpty) _more, ...trailingOrder];
    _measureIndicator();
    // Scrolls only so that a font wider than measured is cut, not an error.
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Stack(
        key: _stripKey,
        alignment: Alignment.centerLeft,
        children: [
          if (_indicator case final rect?)
            AnimatedPositioned(
              duration: tk.expressive,
              curve: Easing.emphasizedDecelerate,
              left: rect.left,
              top: rect.top,
              width: rect.width,
              height: rect.height,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: tk.aurora,
                  border: tk.auroraRim,
                  borderRadius: BorderRadius.circular(rect.height / 2),
                  boxShadow: [BoxShadow(color: tk.auroraColors[1].withValues(alpha: 0.4), blurRadius: 16)],
                ),
              ),
            ),
          Row(
            children: [
              for (final entry in shown)
                _NavLabel(
                  key: _itemKeys.putIfAbsent(entry.key, GlobalKey.new),
                  label: entry.label,
                  tab: entry.tab,
                  selected: entry.selected,
                  focusNode: _node(entry.key),
                  onTap: entry.onTap,
                ),
              if (inMenu.isNotEmpty) _buildMore(context, inMenu),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMore(BuildContext context, List<_NavEntry> entries) {
    final tk = tokens(context);
    final selected = entries.any((entry) => entry.selected);
    return SizedBox(
      width: _moreWidth,
      child: Focus(
        focusNode: _node(_more),
        onKeyEvent: (_, event) => _activate(event, () => _moreKey.currentState?.showButtonMenu()),
        child: AppMenuButton<String>(
          key: _moreKey,
          tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
          // The number of new episodes goes where the watchlist went.
          icon: NewEpisodesMark(
            tab: entries.any((entry) => entry.tab == NavigationTabId.watchlist)
                ? NavigationTabId.watchlist
                : NavigationTabId.libraries,
            child: AppIcon(Symbols.more_horiz_rounded, color: selected ? tk.accent : null),
          ),
          entriesBuilder: (_) => [
            for (final entry in entries)
              AppMenuItem<String>(value: entry.key, icon: entry.icon, label: entry.label, selected: entry.selected),
          ],
          onSelected: (key) => entries.where((entry) => entry.key == key).firstOrNull?.onTap(),
        ),
      ),
    );
  }
}

KeyEventResult _activate(KeyEvent event, VoidCallback action) {
  final isActivate =
      event.logicalKey == LogicalKeyboardKey.enter ||
      event.logicalKey == LogicalKeyboardKey.select ||
      event.logicalKey == LogicalKeyboardKey.gameButtonA ||
      event.logicalKey == LogicalKeyboardKey.space;
  if (!isActivate) return KeyEventResult.ignored;
  if (event is KeyDownEvent) action();
  return KeyEventResult.handled;
}

class _NavLabel extends StatefulWidget {
  const _NavLabel({
    super.key,
    required this.label,
    required this.selected,
    required this.focusNode,
    required this.onTap,
    this.tab,
  });

  static const textStyle = TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600);

  /// What the pill adds to the width of its text: padding and ring.
  static const double sidePadding = 36;

  final String label;
  final NavigationTabId? tab;
  final bool selected;
  final FocusNode focusNode;
  final VoidCallback onTap;

  @override
  State<_NavLabel> createState() => _NavLabelState();
}

class _NavLabelState extends State<_NavLabel> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final ring = _focused && InputModeTracker.isKeyboardMode(context);
    final color = widget.selected
        ? tk.onAurora
        : _hovered || ring
        ? tk.text
        : tk.text.withValues(alpha: 0.72);
    return Semantics(
      button: true,
      selected: widget.selected,
      child: Focus(
        focusNode: widget.focusNode,
        onFocusChange: (value) => setState(() => _focused = value),
        onKeyEvent: (_, event) => _activate(event, widget.onTap),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: ring ? tk.text : Colors.transparent, width: 2),
              ),
              child: AnimatedDefaultTextStyle(
                duration: tk.normal,
                style: _NavLabel.textStyle.copyWith(color: color),
                child: switch (widget.tab) {
                  final tab? => NewEpisodesMark(
                    tab: tab,
                    offset: const Offset(13, -7),
                    child: Text(widget.label, maxLines: 1),
                  ),
                  null => Text(widget.label, maxLines: 1),
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavIcon extends StatelessWidget {
  const _NavIcon({
    required this.icon,
    required this.tooltip,
    required this.focusNode,
    required this.onTap,
    this.selected = false,
  });

  final IconData icon;
  final String tooltip;
  final FocusNode focusNode;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return IconButton(
      focusNode: focusNode,
      tooltip: tooltip,
      onPressed: onTap,
      icon: AppIcon(icon, fill: selected ? 1 : 0, color: selected ? tk.accent : tk.text.withValues(alpha: 0.86)),
    );
  }
}
