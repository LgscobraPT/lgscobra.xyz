import 'package:flutter/rendering.dart';

/// Whether something clickable or typable sits at [globalPosition] in [root].
///
/// Every control says so through its mouse cursor, which it sets on touch
/// screens too.
bool hasControlAt(RenderObject? root, Offset globalPosition) {
  if (root is! RenderBox || !root.attached || !root.hasSize) return false;
  final result = BoxHitTestResult();
  root.hitTest(result, position: root.globalToLocal(globalPosition));
  for (final entry in result.path) {
    final target = entry.target;
    if (target is RenderMouseRegion &&
        (target.cursor == SystemMouseCursors.click || target.cursor == SystemMouseCursors.text)) {
      return true;
    }
    if (target is RenderEditable) return true;
  }
  return false;
}
