import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../focus/focusable_button.dart';
import '../focus/focusable_text_field.dart';
import 'app_icon.dart';
import 'pill_input_decoration.dart';
import '../theme/aurora.dart';
import '../theme/mono_tokens.dart';
import '../utils/platform_detector.dart';

/// The pill search field the search screens put above their results, with the
/// clear affordance that appears once there is text: RIGHT out of the field
/// lands on it, LEFT goes back, and both escape down into the results.
///
/// [onBack] stays null unless the host wants the back key — a pushed route
/// needs it for its own pop.
class SearchInputField extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final String hintText;

  /// Names the clear button's focus node.
  final String debugLabel;

  final TvTextInputController? tvTextInputController;
  final VoidCallback? onNavigateLeft;
  final VoidCallback? onNavigateDown;
  final VoidCallback? onEditingComplete;
  final VoidCallback? onBack;

  /// Bare large words over a line instead of a pill, where the search is what
  /// the page is about.
  final bool large;

  /// More of the answer is on its way; the line of a [large] field shows it.
  final bool busy;

  /// Take turns with [hintText] while the field is empty.
  final List<String> examples;

  const SearchInputField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.hintText,
    required this.debugLabel,
    this.tvTextInputController,
    this.onNavigateLeft,
    this.onNavigateDown,
    this.onEditingComplete,
    this.onBack,
    this.large = false,
    this.busy = false,
    this.examples = const [],
  });

  @override
  State<SearchInputField> createState() => _SearchInputFieldState();
}

class _SearchInputFieldState extends State<SearchInputField> {
  late final FocusNode _clearFocusNode = FocusNode(debugLabel: '${widget.debugLabel}.clear');

  @override
  void dispose() {
    _clearFocusNode.dispose();
    super.dispose();
  }

  void _clearSearch() {
    widget.controller.clear();
    widget.focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final hasText = widget.controller.text.isNotEmpty;
    final large = widget.large;
    final tk = tokens(context);
    final faint = tk.text.withValues(alpha: 0.42);
    final style = large
        ? DefaultTextStyle.of(
            context,
          ).style.copyWith(color: tk.text, fontSize: 34, height: 1.25, fontWeight: FontWeight.w800, letterSpacing: -1)
        : Theme.of(context).textTheme.bodyLarge ?? const TextStyle();
    final showsExamples = !hasText && widget.examples.isNotEmpty;
    final suffix = hasText ? const SizedBox(width: 48) : null;
    final field = large
        ? InputDecoration(
            filled: false,
            hintStyle: style.copyWith(color: faint),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(vertical: 13),
            prefixIcon: Padding(
              padding: const EdgeInsets.only(right: 18),
              child: AppIcon(Symbols.search_rounded, size: 34, color: tk.text.withValues(alpha: 0.7)),
            ),
            prefixIconConstraints: const BoxConstraints(minWidth: 52, minHeight: 64),
            suffixIcon: suffix,
          )
        : pillInputDecoration(context, prefixIcon: const AppIcon(Symbols.search_rounded, fill: 1), suffixIcon: suffix);
    return Padding(
      padding: EdgeInsets.fromLTRB(PlatformDetector.pageGutter(context), 0, PlatformDetector.pageGutter(context), 16),
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          FocusableTextField(
            style: large ? style : null,
            controller: widget.controller,
            focusNode: widget.focusNode,
            tvTextInputController: widget.tvTextInputController,
            textInputAction: TextInputAction.search,
            onNavigateLeft: widget.onNavigateLeft,
            onNavigateRight: hasText ? _clearFocusNode.requestFocus : null,
            onNavigateDown: widget.onNavigateDown,
            onEditingComplete: widget.onEditingComplete,
            onBack: widget.onBack,
            decoration: showsExamples
                ? field.copyWith(
                    hint: Semantics(
                      label: widget.hintText,
                      excludeSemantics: true,
                      child: _Examples(
                        texts: [widget.hintText, ...widget.examples],
                        style: style.copyWith(color: faint),
                      ),
                    ),
                  )
                : field.copyWith(hintText: widget.hintText),
          ),
          if (large)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: IgnorePointer(
                child: _FocusLine(focusNode: widget.focusNode, busy: widget.busy),
              ),
            ),
          if (hasText)
            FocusableButton(
              focusNode: _clearFocusNode,
              onPressed: _clearSearch,
              onNavigateLeft: widget.focusNode.requestFocus,
              onNavigateDown: widget.onNavigateDown,
              autoScroll: false,
              child: IconButton(icon: const AppIcon(Symbols.clear_rounded, fill: 1), onPressed: _clearSearch),
            ),
        ],
      ),
    );
  }
}

/// The line under a large field; it lights up from the left when typing can
/// begin.
class _FocusLine extends StatelessWidget {
  const _FocusLine({required this.focusNode, required this.busy});

  final FocusNode focusNode;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return SizedBox(
      height: 2,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: tk.text.withValues(alpha: 0.14)),
          ListenableBuilder(
            listenable: focusNode,
            builder: (context, child) => AnimatedFractionallySizedBox(
              duration: const Duration(milliseconds: 420),
              curve: Easing.emphasizedDecelerate,
              alignment: Alignment.centerLeft,
              widthFactor: focusNode.hasFocus ? 1 : 0,
              child: child,
            ),
            child: DecoratedBox(decoration: BoxDecoration(gradient: tk.auroraLine)),
          ),
          if (busy)
            LinearProgressIndicator(
              minHeight: 2,
              color: tk.text.withValues(alpha: 0.7),
              backgroundColor: Colors.transparent,
            ),
        ],
      ),
    );
  }
}

/// Shows its texts one after the other, each rising into the last one's place.
class _Examples extends StatefulWidget {
  const _Examples({required this.texts, required this.style});

  final List<String> texts;
  final TextStyle style;

  @override
  State<_Examples> createState() => _ExamplesState();
}

class _ExamplesState extends State<_Examples> {
  late final Timer _turns = Timer.periodic(const Duration(milliseconds: 3600), (_) {
    // Not while another page is in front.
    if (TickerMode.valuesOf(context).enabled) setState(() => _shown++);
  });
  int _shown = 0;

  @override
  void initState() {
    super.initState();
    _turns;
  }

  @override
  void dispose() {
    _turns.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 520),
    switchInCurve: const Interval(0.35, 1, curve: Easing.emphasizedDecelerate),
    switchOutCurve: const Interval(0.55, 1, curve: Curves.easeIn),
    layoutBuilder: (current, previous) => Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
    transitionBuilder: (child, animation) => FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.28), end: Offset.zero).animate(animation),
        child: child,
      ),
    ),
    child: Text(
      widget.texts[_shown % widget.texts.length],
      key: ValueKey(_shown),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: widget.style,
    ),
  );
}
