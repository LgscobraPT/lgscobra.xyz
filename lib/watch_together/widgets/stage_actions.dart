import 'package:flutter/material.dart';

import '../../focus/focusable_button.dart';
import '../../theme/aurora.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/loading_indicator_box.dart';

/// A button of the Watch Together page, for keys as well as the mouse.
class StageButton extends StatelessWidget {
  const StageButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.main = false,
    this.busy = false,
    this.autofocus = false,
    this.expand = false,
    this.dense = false,
    this.stacked = false,
    this.height = 46,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;

  /// The one thing to do here.
  final bool main;
  final bool busy;
  final bool autofocus;

  /// Fills the width it is given; a long label then shrinks to fit.
  final bool expand;

  /// Smaller words, for a line shared by several.
  final bool dense;

  /// The icon over the words, where even [dense] has no width for both.
  final bool stacked;
  final double height;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: dense ? TextStyle(fontSize: stacked ? 12.5 : 13) : null,
    );
    final content = Flex(
      direction: stacked ? Axis.vertical : Axis.horizontal,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (busy) ...[
          const LoadingIndicatorBox(size: 18),
          const SizedBox(width: 10),
        ] else if (icon case final icon?) ...[
          AppIcon(
            icon,
            fill: 1,
            size: stacked
                ? 19
                : dense
                ? 16
                : main
                ? 22
                : 19,
          ),
          SizedBox(width: dense ? 6 : 8, height: stacked ? 4 : 0),
        ],
        // Shrinking needs a label that keeps its own width.
        if (expand) text else Flexible(child: text),
      ],
    );
    final child = expand ? FittedBox(fit: BoxFit.scaleDown, child: content) : content;
    return FocusableButton(
      useBackgroundFocus: true,
      autofocus: autofocus,
      onPressed: onPressed,
      child: main
          ? AuroraButton(height: height, expand: expand, onPressed: onPressed, child: child)
          : GlassButton(size: height, expand: expand, onPressed: onPressed, child: child),
    );
  }
}

/// What can be done with the title on the screen. In a row where they all
/// fit; otherwise the main one over the full width and the others sharing the
/// line under it, so that no button is ever left over on a line of its own.
class StageActions extends StatelessWidget {
  const StageActions({super.key, this.main, this.others = const []});

  /// What a button needs of a row, on average.
  static const _buttonWidth = 195.0;

  final StageButton? main;
  final List<StageButton> others;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final main = this.main;
      if (constraints.maxWidth >= _buttonWidth * (others.length + (main == null ? 0 : 1))) {
        return Wrap(spacing: 10, runSpacing: 10, children: [?main, ...others]);
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (main != null) _wide(main, 50),
          if (main != null && others.isNotEmpty) const SizedBox(height: 10),
          if (others.isNotEmpty) StageButtonRow(children: others),
        ],
      );
    },
  );
}

/// Buttons that share a line in equal parts.
class StageButtonRow extends StatelessWidget {
  const StageButtonRow({super.key, required this.children, this.height = 44});

  final List<StageButton> children;
  final double height;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Row(
      children: [
        for (final (i, button) in children.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          // All of a line change size together.
          Expanded(
            child: switch (constraints.maxWidth / children.length) {
              < 115 => _wide(button, height + 12, dense: true, stacked: true),
              final each => _wide(button, height, dense: each < 145),
            },
          ),
        ],
      ],
    ),
  );
}

StageButton _wide(StageButton button, double height, {bool dense = false, bool stacked = false}) => StageButton(
  key: button.key,
  label: button.label,
  icon: button.icon,
  main: button.main,
  busy: button.busy,
  autofocus: button.autofocus,
  onPressed: button.onPressed,
  expand: true,
  dense: dense,
  stacked: stacked,
  height: height,
);
