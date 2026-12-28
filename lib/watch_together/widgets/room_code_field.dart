import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:openwatchparty/openwatchparty.dart' as owp;

import '../../focus/focusable_button.dart';
import '../../focus/focusable_text_field.dart';
import '../../i18n/strings.g.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/loading_indicator_box.dart';
import '../services/watch_party_relays.dart';
import 'watch_labels.dart';

/// A room code typed or pasted into six boxes, `K7M Q2X`. A complete code
/// joins by itself; the button is there for a second try.
class RoomCodeField extends StatefulWidget {
  const RoomCodeField({
    super.key,
    required this.onJoin,
    required this.onCancel,
    this.joining = false,
    this.enabled = true,
    this.error,
  });

  /// Gets a well-formed code, without its dash.
  final ValueChanged<String> onJoin;

  /// Stops the join that [joining] tells of.
  final VoidCallback onCancel;
  final bool joining;
  final bool enabled;

  /// Why the last join failed.
  final String? error;

  @override
  State<RoomCodeField> createState() => _RoomCodeFieldState();
}

class _RoomCodeFieldState extends State<RoomCodeField> with SingleTickerProviderStateMixin {
  final _controller = TextEditingController();
  final _fieldFocus = FocusNode(debugLabel: 'RoomCode');
  final _pasteFocus = FocusNode(debugLabel: 'RoomCodePaste');
  final _joinFocus = FocusNode(debugLabel: 'RoomCodeJoin');
  late final _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 380));
  String? _error;

  String get _symbols => _controller.text.replaceAll('-', '');

  @override
  void didUpdateWidget(RoomCodeField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.error != null && widget.error != oldWidget.error) _refuse(widget.error!);
  }

  @override
  void dispose() {
    _controller.dispose();
    _fieldFocus.dispose();
    _pasteFocus.dispose();
    _joinFocus.dispose();
    _shake.dispose();
    super.dispose();
  }

  void _refuse(String error) {
    _error = error;
    if (!MediaQuery.disableAnimationsOf(context)) unawaited(_shake.forward(from: 0));
  }

  void _changed(String _) {
    setState(() => _error = null);
    if (_symbols.length == 6) _join();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final code = roomCodeIn(data?.text ?? '');
    if (code == null) {
      setState(() => _refuse(t.watchTogether.noCodeInClipboard));
      return;
    }
    final text = owp.formatCode(code);
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _changed(text);
  }

  void _join() {
    if (!widget.enabled) return;
    final code = normalizeRoomCode(_controller.text);
    if (code == null) {
      setState(() => _refuse(watchErrorText(owp.ErrorCode.invalidCode)));
      return;
    }
    setState(() => _error = null);
    widget.onJoin(code);
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final scheme = Theme.of(context).colorScheme;
    final VoidCallback? second = widget.joining
        ? widget.onCancel
        : widget.enabled
        ? _paste
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedBuilder(
          animation: _shake,
          builder: (context, child) => Transform.translate(
            offset: Offset(math.sin(_shake.value * math.pi * 6) * 9 * (1 - _shake.value), 0),
            child: child,
          ),
          child: Stack(
            children: [
              ListenableBuilder(
                listenable: Listenable.merge([_controller, _fieldFocus]),
                builder: (context, _) =>
                    RoomCodeBoxes(symbols: _symbols, focused: _fieldFocus.hasFocus, failed: _error != null),
              ),
              // The boxes only show what this field, laid over them, holds.
              Positioned.fill(
                child: Theme(
                  data: Theme.of(context).copyWith(
                    textSelectionTheme: const TextSelectionThemeData(
                      cursorColor: Colors.transparent,
                      selectionColor: Colors.transparent,
                    ),
                  ),
                  child: FocusableTextField(
                    controller: _controller,
                    focusNode: _fieldFocus,
                    enabled: widget.enabled,
                    autocorrect: false,
                    enableSuggestions: false,
                    enableInteractiveSelection: false,
                    keyboardType: TextInputType.visiblePassword,
                    textCapitalization: TextCapitalization.characters,
                    textInputAction: TextInputAction.go,
                    inputFormatters: const [RoomCodeInputFormatter()],
                    style: const TextStyle(color: Colors.transparent, fontSize: 24),
                    decoration: InputDecoration(
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
                      hintText: t.watchTogether.roomCode,
                      hintStyle: const TextStyle(color: Colors.transparent),
                    ),
                    onChanged: _changed,
                    onSubmitted: (_) => _join(),
                    onNavigateDown: _joinFocus.requestFocus,
                  ),
                ),
              ),
            ],
          ),
        ),
        AnimatedSize(
          duration: tk.normal,
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: _error == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_error!, style: TextStyle(fontSize: 13.5, height: 1.35, color: scheme.error)),
                ),
        ),
        const SizedBox(height: 16),
        // A long language shrinks to its half of the line.
        Row(
          children: [
            Expanded(
              child: FocusableButton(
                focusNode: _joinFocus,
                useBackgroundFocus: true,
                onPressed: widget.enabled ? _join : null,
                onNavigateUp: _fieldFocus.requestFocus,
                onNavigateRight: _pasteFocus.requestFocus,
                child: AuroraButton(
                  height: 44,
                  expand: true,
                  onPressed: widget.enabled ? _join : null,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.joining) ...[const LoadingIndicatorBox(size: 18), const SizedBox(width: 10)],
                        Text(widget.joining ? t.watchTogether.joiningRoom : t.watchTogether.joinRoom),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            // While a join is under way, the way out of it.
            Expanded(
              child: FocusableButton(
                focusNode: _pasteFocus,
                useBackgroundFocus: true,
                onPressed: second,
                onNavigateUp: _fieldFocus.requestFocus,
                onNavigateLeft: _joinFocus.requestFocus,
                child: GlassButton(
                  size: 44,
                  expand: true,
                  onPressed: second,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppIcon(widget.joining ? Symbols.close_rounded : Symbols.content_paste_rounded, size: 18),
                        const SizedBox(width: 8),
                        Text(widget.joining ? t.common.cancel : t.watchTogether.paste),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The six symbols of a room code, three and three.
class RoomCodeBoxes extends StatelessWidget {
  const RoomCodeBoxes({super.key, required this.symbols, this.focused = false, this.failed = false});

  final String symbols;
  final bool focused;
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final error = Theme.of(context).colorScheme.error;
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 260;
          final gap = narrow ? 5.0 : 8.0;
          final middle = narrow ? 16.0 : 22.0;
          final width = ((constraints.maxWidth - gap * 4 - middle) / 6).clamp(24.0, 58.0);
          Widget box(int index) {
            final next = focused && index == math.min(symbols.length, 5);
            return AnimatedContainer(
              duration: tk.fast,
              width: width,
              height: width * 1.22,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: tk.text.withValues(alpha: next ? 0.12 : 0.06),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: failed
                      ? error
                      : next
                      ? tk.accent
                      : tk.text.withValues(alpha: index < symbols.length ? 0.32 : 0.14),
                  width: next || failed ? 1.6 : 1,
                ),
              ),
              child: Text(
                index < symbols.length ? symbols[index] : '',
                style: TextStyle(fontSize: width * 0.5, height: 1, fontWeight: FontWeight.w700, color: tk.text),
              ),
            );
          }

          return Row(
            children: [
              for (var i = 0; i < 6; i++) ...[
                if (i == 3)
                  SizedBox(
                    width: middle,
                    child: Center(child: Container(width: 9, height: 2, color: tk.text.withValues(alpha: 0.35))),
                  )
                else if (i > 0)
                  SizedBox(width: gap),
                box(i),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// Room code entry: letters and digits only, upper case, at most 6 symbols,
/// grouped as `K7M-Q2X`. Whatever separators the user types or pastes drop
/// out; symbols outside the code alphabet stay, so the join can say the code
/// is wrong instead of silently eating them.
class RoomCodeInputFormatter extends TextInputFormatter {
  const RoomCodeInputFormatter();

  static final _notSymbol = RegExp('[^A-Z0-9]');

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final symbols = newValue.text.toUpperCase().replaceAll(_notSymbol, '');
    final kept = symbols.length > 6 ? symbols.substring(0, 6) : symbols;
    final text = kept.length > 3 ? '${kept.substring(0, 3)}-${kept.substring(3)}' : kept;
    // Keep the caret after the same number of symbols.
    final caret = newValue.selection.isValid ? newValue.selection.extentOffset : newValue.text.length;
    final before = newValue.text
        .substring(0, caret.clamp(0, newValue.text.length))
        .toUpperCase()
        .replaceAll(_notSymbol, '')
        .length
        .clamp(0, kept.length);
    final offset = before > 3 ? before + 1 : before;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}

/// The room code in [message]: the whole text as a code, else the first word in
/// it written like one (an invite message): `K7M-Q2X` first, then a word with
/// a digit. A plain word such as "snacks" never counts. Null without one.
String? roomCodeIn(String message) {
  final text = message.replaceAll(_dash, '-');
  final whole = normalizeRoomCode(text);
  if (whole != null) return whole;
  String? withDigit;
  for (final match in _codeWord.allMatches(text)) {
    final word = match[0]!;
    final code = normalizeRoomCode(word);
    if (code == null) continue;
    if (word.contains('-')) return code;
    if (word.contains(_digit)) withDigit ??= code;
  }
  return withDigit;
}

/// The dashes that keyboards and chat apps put in place of a hyphen.
final _dash = RegExp('[\u2010-\u2015]');

final _digit = RegExp('[0-9]');

final _codeWord = RegExp(r'(?<![A-Za-z0-9])[A-Za-z0-9]{3}-?[A-Za-z0-9]{3}(?![A-Za-z0-9])');
