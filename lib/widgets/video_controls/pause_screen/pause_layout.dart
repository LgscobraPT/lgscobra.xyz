import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'pause_time.dart' show PauseTimeShape;

enum PauseArrangement {
  /// A computer or a television: one line above the timeline, with the title at
  /// its left and the time at its right.
  wide,

  /// A tablet on its side: the time in the same place. The title is at the top
  /// there, and the small button below it.
  tablet,

  /// A phone on its side: the time below the title, where it leaves subtitles
  /// alone.
  across,

  /// An upright phone: in the black below the picture.
  below,
}

/// Where the pause screen puts its things. The picture itself never moves, and
/// nothing goes by its shape.
@immutable
class PauseLayout {
  const PauseLayout._(
    this.arrangement, {
    required this.side,
    required this.time,
    required this.timeShape,
    required this.cast,
    this.extras,
  });

  final PauseArrangement arrangement;

  /// The margin left and right.
  final double side;

  /// The time with how the evening goes on. When [PauseArrangement.wide] it
  /// stands among the player's buttons, at the end of the title's line.
  final Rect time;
  final PauseTimeShape timeShape;

  /// The small button, where it goes neither with the title nor with the time.
  final Offset? extras;

  /// Everybody in the film, instead of the time.
  final Rect cast;

  /// Below this width the player's buttons move together.
  static const double _compactWidth = 760;

  static const double _top = 60;
  static const double _bottom = 196;
  static const double _compactBottom = 146;

  /// The time with the evening line above it.
  static const double _timeHeight = 114;

  /// The time on a phone: with the evening line, next to it, and words alone.
  static const double _stackedHeight = 88;
  static const double _besideHeight = 58;
  static const double _wordsHeight = 40;

  /// From the window's bottom to the title's.
  static const double _belowTitle = 126;

  /// What a phone's own controls take: half the height of the buttons in the
  /// middle, the title at the top and the timeline at the bottom.
  static const double _touchControls = 42;
  static const double _touchTop = 74;
  static const double _touchBottom = 62;

  /// Where the title begins there, next to the way back.
  static const double _touchTitle = 88;

  /// Between the title and the time.
  static const double _gap = 36;

  /// Null where there is no room for it.
  ///
  /// [aspect] is the picture's own; [fills] that it covers the whole window,
  /// cropped or stretched. [touch] is a phone's or tablet's control layout.
  static PauseLayout? resolve({
    required Size size,
    required EdgeInsets padding,
    required double aspect,
    required bool fills,
    required bool touch,
  }) {
    if (size.isEmpty || !aspect.isFinite || aspect <= 0) return null;
    if (!touch) return _wide(size);
    if (size.width >= size.height) return _across(size, padding);
    return _below(size, padding, fills ? size.height : (size.height + size.width / aspect) / 2);
  }

  static PauseLayout? _wide(Size size) {
    final compact = size.width < _compactWidth;
    final side = compact ? 20.0 : 40.0;
    final right = size.width - side;
    final cast = Rect.fromLTRB(
      right - (size.width * 0.3).clamp(220.0, 420.0),
      _top,
      right,
      size.height - (compact ? _compactBottom : _bottom),
    );
    if (size.width < 560 || cast.height < 170) return null;
    return PauseLayout._(
      PauseArrangement.wide,
      side: side,
      time: _timeAt(right, size.height - _belowTitle, compact ? 200 : _timeWidth(size)),
      timeShape: PauseTimeShape.end,
      cast: cast,
    );
  }

  static double _timeWidth(Size size) => (size.width * 0.22).clamp(250.0, 440.0);

  static Rect _timeAt(double right, double bottom, double width) =>
      Rect.fromLTWH(right - width, bottom - _timeHeight, width, _timeHeight);

  static PauseLayout? _across(Size size, EdgeInsets padding) {
    final side = math.max(padding.right, padding.left) + 16;
    final right = size.width - side;
    final middle = padding.top + (size.height - padding.vertical) / 2;
    final bottom = size.height - padding.bottom - _touchBottom;
    // Lined up with the title above it.
    final title = Offset(padding.left + _touchTitle, padding.top + _touchTop);
    // It covers the buttons at its side while it is up.
    final cast = Rect.fromLTRB(right - math.min(360, size.width / 2 - side), padding.top + 60, right, bottom);
    if (bottom - middle - _touchControls >= _timeHeight + 40) {
      return PauseLayout._(
        PauseArrangement.tablet,
        side: side,
        time: _timeAt(right, bottom, _timeWidth(size)),
        timeShape: PauseTimeShape.end,
        extras: title,
        cast: cast,
      );
    }
    final time = Rect.fromLTRB(title.dx, title.dy, right, middle - _touchControls);
    if (size.width < 480 || time.height < 38) return null;
    return PauseLayout._(
      PauseArrangement.across,
      side: side,
      time: time,
      timeShape: time.width > 440 && time.height >= _besideHeight ? PauseTimeShape.beside : PauseTimeShape.words,
      cast: cast,
    );
  }

  /// [picture] is where the film ends.
  static PauseLayout? _below(Size size, EdgeInsets padding, double picture) {
    final room = Rect.fromLTRB(0, picture + 14, size.width, size.height - padding.bottom - _touchBottom - 24);
    if (room.height < _wordsHeight) return null;
    final stacked = room.height >= _stackedHeight;
    return PauseLayout._(
      PauseArrangement.below,
      side: 16,
      time: Rect.fromLTRB(16, room.bottom - (stacked ? _stackedHeight : _wordsHeight), size.width - 16, room.bottom),
      timeShape: stacked ? PauseTimeShape.stacked : PauseTimeShape.words,
      cast: room,
    );
  }

  /// How far from the window's edge the title may reach when
  /// [PauseArrangement.wide].
  double get titleRoom => time.left - _gap;

  @override
  bool operator ==(Object other) =>
      other is PauseLayout &&
      other.arrangement == arrangement &&
      other.side == side &&
      other.time == time &&
      other.timeShape == timeShape &&
      other.extras == extras &&
      other.cast == cast;

  @override
  int get hashCode => Object.hash(arrangement, side, time, timeShape, extras, cast);
}
