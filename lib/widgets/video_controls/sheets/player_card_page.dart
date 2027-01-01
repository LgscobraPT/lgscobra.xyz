import 'package:flutter/material.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../focus/key_event_utils.dart';
import '../../bottom_sheet_header.dart';

/// A page of the cards that open from the player's buttons.
///
/// The page is as tall as [child] wants to be, up to the height of the card,
/// so [child] should shrink-wrap.
class PlayerCardPage extends StatelessWidget {
  const PlayerCardPage({super.key, this.title, this.header, this.onBack, this.footer, required this.child})
    : assert(title != null || header != null);

  final String? title;

  /// Takes the place of [title], such as the tabs of the card.
  final Widget? header;

  /// Goes back to the page this one was opened from.
  final VoidCallback? onBack;

  /// Stays in place below [child].
  final Widget? footer;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final page = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (header case final header?)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: SheetCardHeader(
              flush: true,
              title: Align(alignment: AlignmentDirectional.centerStart, child: header),
              onBack: onBack,
            ),
          )
        else
          SheetCardHeader(title: Text(title!), onBack: onBack),
        Flexible(child: child),
        ?footer,
      ],
    );
    final back = onBack;
    if (back == null) return page;
    // Back returns to the page before instead of closing the whole card.
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (node, event) =>
          event.logicalKey.isBackKey ? handleBackKeyAction(event, back) : KeyEventResult.ignored,
      child: page,
    );
  }
}
