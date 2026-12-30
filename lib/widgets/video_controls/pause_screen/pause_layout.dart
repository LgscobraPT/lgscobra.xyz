import 'dart:math' as math;

import 'package:flutter/widgets.dart';

enum PauseArrangement {
  /// The picture steps aside and the cast stands next to it.
  aside,

  /// The picture stays, and the cast stands over its right side.
  over,

  /// An upright phone: the cast stands in the black below the picture.
  below,
}

/// Where the picture and the cast go while the pause screen is up.
@immutable
class PauseLayout {
  const PauseLayout._(this.arrangement, {required this.panel, required this.from, required this.to});

  final PauseArrangement arrangement;

  /// The cast.
  final Rect panel;

  /// The picture while it plays, and on the pause screen. The same unless the
  /// picture steps [PauseArrangement.aside].
  final Rect from;
  final Rect to;

  static const double _top = 60;
  static const double _bottom = 196;
  static const double _compactBottom = 146;
  static const double _gap = 36;

  /// Half the width of a phone's play, back, forward and next buttons, which
  /// stand in the middle of the picture.
  static const double _touchControls = 176;
  static const double _touchTop = 60;
  static const double _touchBottom = 86;

  /// Null where there is no room for it.
  ///
  /// [aspect] is the picture's own; [fills] that it covers the whole window,
  /// cropped or stretched. [touch] is a phone's or tablet's control layout.
  static PauseLayout? resolve({
    required Size size,
    required EdgeInsets padding,
    required double aspect,
    required bool fills,
    required bool movesPicture,
    required bool touch,
  }) {
    if (size.isEmpty || !aspect.isFinite || aspect <= 0) return null;
    final window = Offset.zero & size;
    final from = fills ? window : fit(aspect, window);

    if (touch) {
      if (size.height > size.width) {
        final bottom = size.height - padding.bottom - _touchBottom;
        final panel = Rect.fromLTRB(0, from.bottom + 14, size.width, bottom);
        if (panel.height < 132) return null;
        return PauseLayout._(PauseArrangement.below, panel: panel, from: from, to: from);
      }
      final right = math.max(padding.right, 16.0);
      final width = math.min(360.0, size.width / 2 - _touchControls - right);
      final panel = Rect.fromLTWH(
        size.width - right - width,
        padding.top + _touchTop,
        width,
        size.height - padding.top - _touchTop - _touchBottom,
      );
      if (panel.width < 180 || panel.height < 150) return null;
      return PauseLayout._(PauseArrangement.over, panel: panel, from: from, to: from);
    }

    final compact = size.width < 760;
    final side = compact ? 20.0 : 40.0;
    final width = (size.width * 0.3).clamp(220.0, 420.0);
    final panel = Rect.fromLTRB(
      size.width - side - width,
      _top,
      size.width - side,
      size.height - (compact ? _compactBottom : _bottom),
    );
    if (size.width < 560 || panel.height < 170) return null;
    if (!movesPicture) return PauseLayout._(PauseArrangement.over, panel: panel, from: from, to: from);

    final room = Rect.fromLTRB(side, panel.top, panel.left - (compact ? 20 : _gap), panel.bottom);
    return PauseLayout._(
      PauseArrangement.aside,
      panel: panel,
      from: from,
      to: fit(fills ? size.aspectRatio : aspect, room),
    );
  }

  /// The largest box of [aspect] in the middle of [room].
  static Rect fit(double aspect, Rect room) {
    final width = math.min(room.width, room.height * aspect);
    return Rect.fromCenter(center: room.center, width: width, height: width / aspect);
  }

  @override
  bool operator ==(Object other) =>
      other is PauseLayout &&
      other.arrangement == arrangement &&
      other.panel == panel &&
      other.from == from &&
      other.to == to;

  @override
  int get hashCode => Object.hash(arrangement, panel, from, to);
}
