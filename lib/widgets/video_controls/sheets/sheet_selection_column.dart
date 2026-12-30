import 'dart:async';

import 'package:flutter/material.dart';

import '../../../utils/scroll_utils.dart';
import '../../../widgets/overlay_sheet.dart';

/// Per-row handle handed to [SheetSelectionColumn.itemBuilder].
abstract class SheetSelectionColumnScope {
  /// Key for the row at [index]. Only the first row is keyed, so the one-time
  /// initial scroll can measure a real item height.
  Key? keyFor(int index);

  /// Runs an async selection: re-entrant taps are ignored while one is in
  /// flight, a progress bar is shown meanwhile, and the sheet is closed once
  /// [action] completes.
  void runExclusive(Future<void> Function() action);
}

/// A list of a player card of which one row is taken: scrolls once to that
/// row, and guards the async selections.
class SheetSelectionColumn extends StatefulWidget {
  final int itemCount;

  /// Row to scroll into view on first build; ignored when null or <= 0.
  final int? initialIndex;
  final Widget Function(BuildContext context, int index, SheetSelectionColumnScope scope) itemBuilder;

  /// Stays in place below the list, or ends it where the card is low.
  final List<Widget> footer;

  const SheetSelectionColumn({
    super.key,
    required this.itemCount,
    required this.initialIndex,
    required this.itemBuilder,
    this.footer = const [],
  });

  @override
  State<SheetSelectionColumn> createState() => _SheetSelectionColumnState();
}

class _SheetSelectionColumnState extends State<SheetSelectionColumn> implements SheetSelectionColumnScope {
  final _initialScroll = InitialItemScrollController();
  bool _selectionPending = false;

  static const double _roomForFooter = 380;

  @override
  void dispose() {
    _initialScroll.dispose();
    super.dispose();
  }

  @override
  Key? keyFor(int index) => index == 0 ? _initialScroll.firstItemKey : null;

  @override
  void runExclusive(Future<void> Function() action) => unawaited(_select(action));

  Future<void> _select(Future<void> Function() action) async {
    if (_selectionPending) return;
    setState(() => _selectionPending = true);
    try {
      await action();
      if (mounted) OverlaySheetController.of(context).close();
    } finally {
      if (mounted) setState(() => _selectionPending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    _initialScroll.maybeScrollTo(widget.initialIndex);

    return LayoutBuilder(
      builder: (context, constraints) {
        final footer = widget.footer;
        final footerInList = constraints.maxHeight < _roomForFooter;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Reserve the bar's 2px unconditionally: growing the column mid-tap
            // would nudge a content-sized sheet, and the host eases that as a twitch.
            SizedBox(height: 2, child: _selectionPending ? const LinearProgressIndicator(minHeight: 2) : null),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                controller: _initialScroll.controller,
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                itemCount: widget.itemCount + (footerInList ? footer.length : 0),
                itemBuilder: (context, index) => index < widget.itemCount
                    ? widget.itemBuilder(context, index, this)
                    : footer[index - widget.itemCount],
              ),
            ),
            if (!footerInList && footer.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                child: Column(mainAxisSize: MainAxisSize.min, children: footer),
              ),
          ],
        );
      },
    );
  }
}
