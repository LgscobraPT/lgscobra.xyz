import 'package:flutter/material.dart';
import 'package:plezy/widgets/app_icon.dart';
import 'package:material_symbols_icons/symbols.dart';
import '../i18n/strings.g.dart';
import '../theme/mono_tokens.dart';

import 'growing_card.dart';
import 'overlay_sheet.dart';

/// A reusable header widget for bottom sheets
/// Provides consistent styling with title, optional leading widget, optional action, and close button
class BottomSheetHeader extends StatelessWidget {
  /// The title text to display
  final String title;

  /// Optional leading widget (e.g., icon or back button)
  /// Takes precedence over [icon] and [onBack]
  final Widget? leading;

  /// Optional action widget (e.g., clear button)
  final Widget? action;

  /// Optional callback when close button is pressed
  /// Defaults to closing the nearest hosted sheet, with modal-route fallback.
  final VoidCallback? onClose;

  /// Optional icon to display as leading widget
  /// Only used if [leading] and [onBack] are null
  final IconData? icon;

  /// Optional color for the icon
  /// Only used when [icon] is provided
  final Color? iconColor;

  /// Optional callback for back button
  /// When provided, displays a back button as the leading widget
  /// Takes precedence over [icon]
  final VoidCallback? onBack;

  final TextStyle? titleStyle;

  /// Optional text color for the title
  /// Only used if [titleStyle] is null
  final Color? titleColor;

  /// Whether to show the bottom border
  /// Defaults to true
  final bool showBorder;

  /// Optional focus node for the close button
  final FocusNode? closeFocusNode;

  const BottomSheetHeader({
    super.key,
    required this.title,
    this.leading,
    this.action,
    this.onClose,
    this.icon,
    this.iconColor,
    this.onBack,
    this.titleStyle,
    this.titleColor,
    this.showBorder = true,
    this.closeFocusNode,
  });

  @override
  Widget build(BuildContext context) {
    if (OverlaySheetController.inCard(context)) {
      return SheetCardHeader(
        title: Text(title),
        onBack: leading == null ? onBack : null,
        leading: leading,
        action: action,
        onClose: onClose,
        closeFocusNode: closeFocusNode,
      );
    }
    final usesBackButton = leading == null && onBack != null;

    Widget? resolvedLeading;
    if (leading != null) {
      resolvedLeading = leading;
    } else if (onBack != null) {
      resolvedLeading = SizedBox(
        width: 24,
        height: kMinInteractiveDimension,
        child: Align(
          alignment: Alignment.centerLeft,
          child: ExcludeSemantics(child: AppIcon(Symbols.arrow_back_rounded, fill: 1, color: iconColor)),
        ),
      );
    } else if (icon != null) {
      resolvedLeading = AppIcon(icon!, fill: 1, color: iconColor);
    }

    final effectiveTitleStyle = titleStyle ?? TextStyle(fontSize: 18, fontWeight: .bold, color: titleColor);

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: showBorder
          ? BoxDecoration(
              border: Border(bottom: BorderSide(color: Theme.of(context).dividerColor)),
            )
          : null,
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                if (resolvedLeading != null) ...[resolvedLeading, const SizedBox(width: 8)],
                Expanded(child: Text(title, style: effectiveTitleStyle)),
                ?action,
                ExcludeFocusTraversal(
                  child: IconButton(
                    focusNode: closeFocusNode,
                    tooltip: t.common.close,
                    icon: AppIcon(Symbols.close_rounded, fill: 1, color: iconColor),
                    onPressed: onClose ?? () => OverlaySheetController.closeAdaptive(context),
                  ),
                ),
              ],
            ),
          ),
          if (usesBackButton)
            PositionedDirectional(
              // Center the hit target (and thus the circular hover/press
              // highlight of the InkResponse) on the 24px arrow glyph, which
              // sits at the row's leading edge inside the 16px padding.
              start: 16 + 12 - kMinInteractiveDimension / 2,
              top: 0,
              bottom: 0,
              width: kMinInteractiveDimension,
              child: ExcludeFocusTraversal(
                child: Semantics(
                  label: MaterialLocalizations.of(context).backButtonTooltip,
                  button: true,
                  child: InkResponse(
                    onTap: onBack,
                    radius: kMinInteractiveDimension / 2,
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The first line of a [SheetCard]: a title, or what stands in for one, and
/// the round buttons to go back and to close.
class SheetCardHeader extends StatelessWidget {
  const SheetCardHeader({
    super.key,
    required this.title,
    this.onBack,
    this.leading,
    this.action,
    this.onClose,
    this.closeFocusNode,
    this.flush = false,
  });

  final Widget title;
  final VoidCallback? onBack;
  final Widget? leading;
  final Widget? action;
  final VoidCallback? onClose;
  final FocusNode? closeFocusNode;

  /// Whether [title] brings its own space around it, as a button does.
  final bool flush;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(onBack == null && !flush ? 20 : 12, 12, 12, 8),
      child: Row(
        children: [
          if (onBack case final back?) ...[
            _RoundButton(
              icon: Symbols.arrow_back_rounded,
              label: MaterialLocalizations.of(context).backButtonTooltip,
              onTap: back,
            ),
            const SizedBox(width: 12),
          ] else if (leading case final leading?) ...[
            leading,
            const SizedBox(width: 12),
          ],
          Expanded(
            child: DefaultTextStyle.merge(
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, letterSpacing: -0.3, color: tk.text),
              child: title,
            ),
          ),
          const SizedBox(width: 8),
          ?action,
          _RoundButton(
            icon: Symbols.close_rounded,
            label: t.common.close,
            focusNode: closeFocusNode,
            onTap: onClose ?? () => OverlaySheetController.closeAdaptive(context),
          ),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.label, required this.onTap, this.focusNode});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    // The back key does the same; arrow keys go through what the card is for.
    return ExcludeFocusTraversal(
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: CardPressable(
          label: label,
          onTap: onTap,
          focusNode: focusNode,
          radius: 18,
          builder: (context, lit) => AnimatedContainer(
            duration: tk.fast,
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: tk.text.withValues(alpha: lit ? 0.16 : 0.07),
            ),
            child: AppIcon(icon, size: 20, color: lit ? tk.text : tk.text.withValues(alpha: 0.75)),
          ),
        ),
      ),
    );
  }
}
