import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/dpad_navigator.dart';
import '../../focus/focus_theme.dart';
import '../../focus/focusable_button.dart';
import '../../focus/key_event_utils.dart';
import '../../i18n/strings.g.dart';
import '../../profiles/active_profile_provider.dart';
import '../../profiles/plex_home_switch.dart';
import '../../profiles/profile.dart';
import '../../profiles/profile_activation.dart' show verifyProfilePin;
import '../../profiles/profile_avatar.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/navigation_transitions.dart';
import '../../utils/platform_detector.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/clickable_cursor.dart';
import 'viewer_accounts.dart';

const _pinLength = 4;

/// Asks for a PIN on a page of its own. Returns it, or null when cancelled.
///
/// With [verify] a wrong PIN is turned down on the spot and the page stays;
/// without it the caller judges, and shows the page again with an
/// [errorMessage].
Future<String?> askForPin(
  BuildContext context, {
  required String name,
  Profile? profile,
  String? errorMessage,
  bool Function(String pin)? verify,
  Future<bool> Function()? onForgot,
}) => _show(
  context,
  (avatarUrl) => PinScreen(
    name: name,
    profile: profile,
    avatarUrl: avatarUrl,
    errorMessage: errorMessage,
    verify: verify,
    onForgot: onForgot,
  ),
  profile,
);

/// Has a new PIN typed twice. Returns it, or null when cancelled.
Future<String?> choosePin(BuildContext context, {required String name, Profile? profile, String? avatarUrl}) => _show(
  context,
  (known) => PinScreen(name: name, profile: profile, avatarUrl: avatarUrl ?? known, choosing: true),
  profile,
);

/// Asks for [profile]'s PIN until it is right, or the account's password has
/// removed it. Null when given up; the PIN is null when it was removed.
Future<({Profile profile, String? pin})?> unlockProfile(BuildContext context, Profile profile) async {
  Profile? unlocked;
  final pin = await askForPin(
    context,
    name: profile.displayName,
    profile: profile,
    verify: (pin) => verifyProfilePin(profile, pin),
    onForgot: () async {
      if (!context.mounted) return false;
      unlocked = await resetForgottenPin(context, profile);
      return unlocked != null;
    },
  );
  if (unlocked case final unlocked?) return (profile: unlocked, pin: null);
  return pin == null ? null : (profile: profile, pin: pin);
}

/// The [PlexHomeSwitchPinPrompt] every UI-side `mintPlexHomeUserToken` caller
/// needs: ask for [displayName]'s PIN, or cancel the switch once [context] is
/// gone. Only the *use* is guarded — build it before the caller's first
/// await, while [context] is still live.
PlexHomeSwitchPinPrompt dialogPinPrompt(BuildContext context, String displayName) =>
    ({String? errorMessage}) async =>
        context.mounted ? askForPin(context, name: displayName, errorMessage: errorMessage) : null;

/// On the root navigator: a PIN guards the opening of a profile, and has to
/// survive the open one being taken down meanwhile.
Future<String?> _show(BuildContext context, Widget Function(String? avatarUrl) page, Profile? profile) {
  final avatarUrl = profile == null
      ? null
      : Provider.of<ActiveProfileProvider?>(context, listen: false)?.avatarUrlFor(profile.id);
  return Navigator.of(context, rootNavigator: true).push(fadeRoute<String>(page(avatarUrl)));
}

class PinScreen extends StatefulWidget {
  const PinScreen({
    super.key,
    required this.name,
    this.profile,
    this.avatarUrl,
    this.errorMessage,
    this.verify,
    this.onForgot,
    this.choosing = false,
  });

  final String name;

  /// Whose picture is shown; without one, a lock is.
  final Profile? profile;
  final String? avatarUrl;

  /// Why the last PIN was not taken, when the caller asks again.
  final String? errorMessage;
  final bool Function(String pin)? verify;

  /// Offers a way out for a forgotten PIN. The page closes once it is true.
  final Future<bool> Function()? onForgot;

  /// Asks for a new PIN, twice.
  final bool choosing;

  @override
  State<PinScreen> createState() => _PinScreenState();
}

class _PinScreenState extends State<PinScreen> with SingleTickerProviderStateMixin {
  static const _columns = 3;
  static const _backspace = -1;

  /// Null leaves a hole beside the 0.
  static const _keys = <List<int?>>[
    [1, 2, 3],
    [4, 5, 6],
    [7, 8, 9],
    [null, 0, _backspace],
  ];

  late final _shake = AnimationController(duration: const Duration(milliseconds: 420), vsync: this)
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed && _rejected) _clear();
    });
  final _padFocus = FocusNode(debugLabel: 'PinKeypad');
  final _forgotFocus = FocusNode(debugLabel: 'PinForgot');

  String _pin = '';

  /// The new PIN as first typed, while it is being repeated.
  String? _chosen;
  late String? _error = widget.errorMessage;

  /// The digits still showing were turned down; the next one starts over.
  bool _rejected = false;
  bool _completed = false;

  int _row = 0;
  int _column = 0;

  /// A remote or the arrow keys are moving over the keypad.
  late bool _navigating = PlatformDetector.isTV();

  /// The key being pressed on a real keyboard.
  int? _typed;

  @override
  void initState() {
    super.initState();
    _padFocus.addListener(_holdFocus);
    if (widget.errorMessage != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _shakeHead();
      });
    }
  }

  @override
  void dispose() {
    _padFocus.removeListener(_holdFocus);
    _padFocus.dispose();
    _forgotFocus.dispose();
    _shake.dispose();
    super.dispose();
  }

  bool get _isCurrent => mounted && ModalRoute.of(context)?.isCurrent == true;

  /// Keeps typed digits coming here while the page is on top: a tap beside
  /// the keys, or the page below asking for focus, would take them away.
  void _holdFocus() {
    if (_padFocus.hasFocus) return;
    setState(() => _typed = null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_isCurrent && !_completed && !_padFocus.hasFocus && !_forgotFocus.hasFocus) _padFocus.requestFocus();
    });
  }

  void _close([String? pin]) {
    if (_completed || !_isCurrent) return;
    _completed = true;
    Navigator.of(context).pop<String>(pin);
  }

  Future<void> _forgot() async {
    if (_completed || !_isCurrent) return;
    if (await widget.onForgot!()) {
      _close();
    } else if (mounted) {
      _clear();
      _padFocus.requestFocus();
    }
  }

  void _clear() => setState(() {
    _pin = '';
    _rejected = false;
  });

  void _press(int key) {
    if (_completed) return;
    if (key == _backspace) {
      if (_rejected) return _clear();
      if (_pin.isNotEmpty) setState(() => _pin = _pin.substring(0, _pin.length - 1));
      return;
    }
    if (_pin.length == _pinLength && !_rejected) return;
    setState(() {
      _pin = _rejected ? '$key' : '$_pin$key';
      _rejected = false;
      _error = null;
    });
    if (_pin.length < _pinLength) return;
    // The last dot fills before the answer.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pin.length == _pinLength) _submit(_pin);
    });
  }

  void _submit(String pin) {
    if (widget.choosing && _chosen == null) {
      setState(() {
        _chosen = pin;
        _pin = '';
      });
    } else if (widget.choosing && pin != _chosen) {
      _chosen = null;
      _reject(t.profiles.pinsDontMatch);
    } else if (widget.verify?.call(pin) == false) {
      _reject(t.profiles.incorrectPinTryAgain);
    } else {
      _close(pin);
    }
  }

  void _reject(String message) {
    setState(() {
      _error = message;
      _rejected = true;
    });
    HapticFeedback.mediumImpact();
    _shakeHead();
  }

  void _shakeHead() {
    if (MediaQuery.disableAnimationsOf(context)) {
      if (_rejected) _clear();
      return;
    }
    _shake.forward(from: 0);
  }

  void _move(int rows, int columns) {
    if (rows > 0 && _row == _keys.length - 1) {
      if (widget.onForgot != null) _forgotFocus.requestFocus();
      return;
    }
    final row = (_row + rows).clamp(0, _keys.length - 1);
    final column = (_column + columns).clamp(0, _columns - 1);
    setState(() {
      _navigating = true;
      _row = row;
      // The hole beside the 0 is not a place to stand.
      _column = _keys[row][column] == null ? 1 : column;
    });
  }

  static final _digits = <LogicalKeyboardKey, int>{
    LogicalKeyboardKey.digit0: 0,
    LogicalKeyboardKey.digit1: 1,
    LogicalKeyboardKey.digit2: 2,
    LogicalKeyboardKey.digit3: 3,
    LogicalKeyboardKey.digit4: 4,
    LogicalKeyboardKey.digit5: 5,
    LogicalKeyboardKey.digit6: 6,
    LogicalKeyboardKey.digit7: 7,
    LogicalKeyboardKey.digit8: 8,
    LogicalKeyboardKey.digit9: 9,
    LogicalKeyboardKey.numpad0: 0,
    LogicalKeyboardKey.numpad1: 1,
    LogicalKeyboardKey.numpad2: 2,
    LogicalKeyboardKey.numpad3: 3,
    LogicalKeyboardKey.numpad4: 4,
    LogicalKeyboardKey.numpad5: 5,
    LogicalKeyboardKey.numpad6: 6,
    LogicalKeyboardKey.numpad7: 7,
    LogicalKeyboardKey.numpad8: 8,
    LogicalKeyboardKey.numpad9: 9,
    LogicalKeyboardKey.backspace: _backspace,
    LogicalKeyboardKey.delete: _backspace,
  };

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    final typed = _digits[event.logicalKey];
    if (typed != null) {
      if (event is KeyUpEvent) {
        if (_typed == typed) setState(() => _typed = null);
      } else if (event is KeyDownEvent || typed == _backspace) {
        setState(() => _typed = typed);
        _press(typed);
      }
      return KeyEventResult.handled;
    }

    final back = handleBackKeyAction(event, _close);
    if (back != KeyEventResult.ignored) return back;
    if (event.isTvSelectEvent || event.isPhysicalKeyboardEnter) {
      if (!_navigating) return KeyEventResult.handled;
      return handleOneShotSelect(event, () => _press(_keys[_row][_column]!));
    }

    final (rows, columns) = switch (event.logicalKey) {
      final key when key.isUpKey => (-1, 0),
      final key when key.isDownKey => (1, 0),
      final key when key.isLeftKey => (0, -1),
      final key when key.isRightKey => (0, 1),
      _ => (0, 0),
    };
    if (rows == 0 && columns == 0) return KeyEventResult.ignored;
    if (event is! KeyUpEvent) _move(rows, columns);
    return KeyEventResult.handled;
  }

  String get _prompt => !widget.choosing
      ? t.profiles.enterPin
      : _chosen == null
      ? t.profiles.choosePin
      : t.profiles.repeatPin;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AuroraBackground(
        child: SafeArea(
          child: Stack(
            fit: StackFit.expand,
            children: [
              LayoutBuilder(
                builder: (context, constraints) => Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                    child: _buildPage(constraints.biggest),
                  ),
                ),
              ),
              Positioned(
                top: 12,
                left: 12,
                child: ExcludeFocus(
                  child: GlassButton(
                    onPressed: _close,
                    size: 44,
                    round: true,
                    tooltip: t.common.back,
                    child: const AppIcon(Symbols.arrow_back_rounded, fill: 1),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPage(Size size) {
    final forgot = widget.onForgot == null
        ? null
        : FocusableButton(
            focusNode: _forgotFocus,
            useBackgroundFocus: true,
            onPressed: _forgot,
            onNavigateUp: _padFocus.requestFocus,
            onBack: _close,
            child: TextButton(onPressed: _forgot, child: Text(t.profiles.forgotPin)),
          );

    // A phone on its side: who on the left, the keys on the right.
    if (size.height < 620 && size.width > size.height) {
      return Row(
        mainAxisAlignment: .center,
        children: [
          SizedBox(
            width: 260,
            child: Column(mainAxisSize: .min, children: [..._buildHead(76), ?forgot]),
          ),
          SizedBox(width: (size.width * 0.06).clamp(16, 64)),
          _buildKeypad(((size.height - 40) / _keys.length - 12).clamp(48, 72)),
        ],
      );
    }
    final head = size.height < 700 ? 76.0 : 96.0;
    final rest = head + 214 + (forgot == null ? 0 : 56) + 40;
    return Column(
      mainAxisSize: .min,
      children: [
        ..._buildHead(head),
        const SizedBox(height: 14),
        _buildKeypad(((size.height - rest) / _keys.length - 14).clamp(52, 78)),
        if (forgot != null) ...[const SizedBox(height: 16), forgot],
      ],
    );
  }

  List<Widget> _buildHead(double avatarSize) {
    final tk = tokens(context);
    final error = Theme.of(context).colorScheme.error;
    return [
      if (widget.profile case final profile?)
        ProfileAvatar(profile: profile, avatarUrl: widget.avatarUrl, size: avatarSize, showLockBadge: false)
      else
        Container(
          width: avatarSize,
          height: avatarSize,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: tk.surface.withValues(alpha: 0.72),
            border: Border.all(color: tk.outline),
          ),
          child: AppIcon(Symbols.lock_rounded, fill: 1, size: avatarSize * 0.42, color: tk.accent),
        ),
      const SizedBox(height: 16),
      Text(
        widget.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 24, height: 1.2, fontWeight: .w700, letterSpacing: -0.4, color: tk.text),
      ),
      const SizedBox(height: 6),
      AnimatedSwitcher(
        duration: tk.normal,
        child: Text(
          _prompt,
          key: ValueKey(_prompt),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 15, height: 1.3, color: tk.textMuted),
        ),
      ),
      const SizedBox(height: 26),
      AnimatedBuilder(
        animation: _shake,
        builder: (context, child) => Transform.translate(offset: Offset(_shakeOffset(_shake.value), 0), child: child),
        child: Semantics(
          label: _prompt,
          value: '${_pin.length}/$_pinLength',
          child: Row(
            mainAxisSize: .min,
            children: [
              for (var i = 0; i < _pinLength; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  child: _Dot(filled: i < _pin.length, color: _rejected ? error : tk.accent),
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 14),
      // Keeps its line, so that nothing moves when a message comes up.
      SizedBox(
        height: 20,
        child: Semantics(
          liveRegion: true,
          child: Text(_error ?? '', style: TextStyle(fontSize: 14, height: 1.3, color: error)),
        ),
      ),
    ];
  }

  /// Three swings to each side that die down.
  static double _shakeOffset(double value) {
    if (value == 0 || value == 1) return 0;
    const swings = [0.0, 12.0, -11.0, 9.0, -7.0, 4.0, -2.0, 0.0];
    final at = value * (swings.length - 1);
    final from = at.floor();
    return swings[from] + (swings[from + 1] - swings[from]) * Curves.easeInOut.transform(at - from);
  }

  Widget _buildKeypad(double keySize) => Focus(
    focusNode: _padFocus,
    autofocus: true,
    onKeyEvent: _onKey,
    child: ListenableBuilder(
      listenable: _padFocus,
      builder: (context, _) => Column(
        mainAxisSize: .min,
        spacing: keySize * 0.18,
        children: [
          for (final (row, keys) in _keys.indexed)
            Row(
              mainAxisSize: .min,
              spacing: keySize * 0.3,
              children: [
                for (final (column, key) in keys.indexed)
                  if (key == null)
                    SizedBox.square(dimension: keySize)
                  else
                    _KeyCap(
                      size: keySize,
                      digit: key == _backspace ? null : key,
                      down: _typed == key,
                      selected: _navigating && _padFocus.hasFocus && row == _row && column == _column,
                      onPressed: () {
                        if (!PlatformDetector.isTV()) _navigating = false;
                        HapticFeedback.selectionClick();
                        _press(key);
                      },
                    ),
              ],
            ),
        ],
      ),
    ),
  );
}

class _Dot extends StatelessWidget {
  const _Dot({required this.filled, required this.color});

  final bool filled;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final duration = MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 160);
    return SizedBox.square(
      dimension: 18,
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: tk.text.withValues(alpha: 0.06),
              border: Border.all(color: tk.text.withValues(alpha: 0.28), width: 1.5),
            ),
          ),
          AnimatedScale(
            scale: filled ? 1 : 0,
            duration: duration,
            curve: filled ? Curves.easeOutBack : Curves.easeIn,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color,
                boxShadow: [BoxShadow(color: color.withValues(alpha: 0.55), blurRadius: 12)],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One round key; without a [digit], the one that takes the last back.
class _KeyCap extends StatefulWidget {
  const _KeyCap({
    required this.size,
    required this.digit,
    required this.down,
    required this.selected,
    required this.onPressed,
  });

  final double size;
  final int? digit;
  final bool down;
  final bool selected;
  final VoidCallback onPressed;

  @override
  State<_KeyCap> createState() => _KeyCapState();
}

class _KeyCapState extends State<_KeyCap> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final down = _pressed || widget.down;
    final isDigit = widget.digit != null;
    final duration = MediaQuery.disableAnimationsOf(context) ? Duration.zero : Duration(milliseconds: down ? 60 : 180);
    final color = down
        ? tk.accent.withValues(alpha: 0.42)
        : _hovered || widget.selected
        ? tk.text.withValues(alpha: 0.16)
        : isDigit
        ? tk.text.withValues(alpha: 0.07)
        : tk.text.withValues(alpha: 0);
    return Semantics(
      button: true,
      label: isDigit ? '${widget.digit}' : MaterialLocalizations.of(context).deleteButtonTooltip,
      onTap: widget.onPressed,
      excludeSemantics: true,
      child: ClickableCursor(
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            onTap: widget.onPressed,
            child: AnimatedScale(
              scale: down ? 0.94 : 1,
              duration: duration,
              child: AnimatedContainer(
                duration: duration,
                width: widget.size,
                height: widget.size,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color,
                  border: Border.all(
                    color: widget.selected
                        ? FocusTheme.getFocusBorderColor(context)
                        : tk.text.withValues(alpha: isDigit ? 0.1 : 0),
                    width: widget.selected ? FocusTheme.focusBorderWidth : 1,
                  ),
                ),
                child: isDigit
                    ? Text(
                        '${widget.digit}',
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(fontSize: widget.size * 0.38, height: 1.1, fontWeight: .w500, color: tk.text),
                      )
                    : AppIcon(Symbols.backspace_rounded, size: widget.size * 0.36, color: tk.textMuted),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
