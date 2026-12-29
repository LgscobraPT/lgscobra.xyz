import 'package:flutter/material.dart';

import '../../focus/focusable_wrapper.dart';
import '../../i18n/strings.g.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';

/// A card of the Watch Together page.
class WatchPanel extends StatelessWidget {
  const WatchPanel({super.key, this.title, this.padding = const EdgeInsets.all(20), required this.child});

  final String? title;
  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Container(
      padding: EdgeInsets.only(top: padding.top, bottom: padding.bottom),
      decoration: BoxDecoration(
        color: tk.surface.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tk.outline),
      ),
      // Tiles inside paint their own hover, which needs something to paint on.
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title case final title?)
              Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, padding.horizontal == 0 ? 8 : 14),
                child: Text(
                  title,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: -0.2, color: tk.text),
                ),
              ),
            Padding(
              padding: EdgeInsets.only(left: padding.left, right: padding.right),
              child: child,
            ),
          ],
        ),
      ),
    );
  }
}

/// Who may pause and skip for the room: the host alone, or everyone.
class ControlChoice extends StatelessWidget {
  const ControlChoice({super.key, required this.everyone, required this.onChanged, this.expand = false});

  final bool everyone;
  final ValueChanged<bool>? onChanged;

  /// Shares the whole width between the two.
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          t.watchTogether.whoControls,
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: tk.text),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: tk.text.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(24)),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            children: [
              for (final (value, label) in [(false, t.watchTogether.onlyMe), (true, t.watchTogether.everyone)])
                Flexible(
                  fit: expand ? FlexFit.tight : FlexFit.loose,
                  child: _Choice(
                    label: label,
                    selected: everyone == value,
                    onSelected: onChanged == null ? null : () => onChanged!(value),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({required this.label, required this.selected, required this.onSelected});

  final String label;
  final bool selected;
  final VoidCallback? onSelected;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return FocusableWrapper(
      borderRadius: 20,
      useBackgroundFocus: !selected,
      disableScale: true,
      descendantsAreFocusable: false,
      checked: selected,
      semanticLabel: label,
      excludeChildSemantics: true,
      onSelect: onSelected,
      child: MouseRegion(
        cursor: onSelected == null ? MouseCursor.defer : SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onSelected,
          child: AnimatedContainer(
            duration: tk.normal,
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            decoration: BoxDecoration(
              gradient: selected ? tk.aurora : null,
              border: selected ? tk.auroraRim : null,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: selected ? tk.onAurora : tk.textMuted,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
