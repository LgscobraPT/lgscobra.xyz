import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'pause_time.dart' show PauseTimeShape;

enum PauseArrangement {
  /// A computer or a television: one line with the title at its left, the time
  /// at its right and the scenes in between.
  wide,

  /// A tablet on its side: the same line above the timeline, without the title.
  /// That stays at the top, and the small button with it.
  tablet,

  /// A phone on its side: above and below the buttons in the middle.
  across,

  /// An upright phone: everything stands in the black below the picture.
  below,
}

/// Where the pause screen puts its things. The picture itself never moves, and
/// on a computer nothing depends on its shape.
@immutable
class PauseLayout {
  const PauseLayout._(
    this.arrangement, {
    required this.picture,
    required this.side,
    required this.scenes,
    required this.time,
    required this.timeShape,
    required this.cast,
    required this.cardHeight,
    this.extras,
  });

  final PauseArrangement arrangement;

  /// What the film covers of the window.
  final Rect picture;

  /// The margin left and right.
  final double side;

  /// Where the scenes go, and the time with how the evening goes on. When
  /// [PauseArrangement.wide] they stand among the player's buttons, and only
  /// the time's width counts.
  final Rect scenes;
  final Rect time;
  final PauseTimeShape timeShape;

  /// The small button, where it does not go with the title or the time.
  final Offset? extras;

  /// Everybody in the film, instead of the scenes and the time.
  final Rect cast;

  /// A scene of 16 by 9. One of another shape covers as much.
  final double cardHeight;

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
  static const double _smallestCard = 52;

  /// From the window's bottom to the title's.
  static const double _belowTitle = 126;

  /// The words below a scene, with the space above them.
  static const double labelHeight = 24;

  /// What a phone's own controls take: half the height of the buttons in the
  /// middle, the title at the top and the timeline at the bottom.
  static const double _touchControls = 42;
  static const double _touchTop = 74;
  static const double _touchBottom = 62;

  /// Where the title begins there, next to the way back.
  static const double _touchTitle = 88;

  /// The shapes a scene's picture can have.
  static const double _narrowest = 1.2;
  static const double _widest = 2.6;

  /// Between the title and the scenes, two scenes, and the last one and the
  /// time.
  static const double titleGap = 32;
  static const double sceneGap = 10;
  static const double timeGap = 36;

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
    final window = Offset.zero & size;
    final picture = fills ? window : fit(aspect, window);
    if (!touch) return _wide(size, picture);
    return size.height > size.width ? _below(size, padding, picture) : _across(size, padding, picture);
  }

  static PauseLayout? _wide(Size size, Rect picture) {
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
      picture: picture,
      side: side,
      scenes: Rect.zero,
      time: _timeAt(right, size.height - _belowTitle, compact ? 200 : _timeWidth(size)),
      timeShape: PauseTimeShape.end,
      cast: cast,
      cardHeight: (size.height * 0.1).clamp(58.0, 140.0),
    );
  }

  static double _timeWidth(Size size) => (size.width * 0.22).clamp(250.0, 440.0);

  static Rect _timeAt(double right, double bottom, double width) =>
      Rect.fromLTWH(right - width, bottom - _timeHeight, width, _timeHeight);

  static PauseLayout? _across(Size size, EdgeInsets padding, Rect picture) {
    final side = math.max(padding.right, padding.left) + 16;
    final middle = padding.top + (size.height - padding.vertical) / 2;
    final bottom = size.height - padding.bottom - _touchBottom;
    // Lined up with the title above it.
    final title = padding.left + _touchTitle;
    // It covers the buttons at its side while it is up.
    final cast = Rect.fromLTRB(
      size.width - side - math.min(360.0, size.width / 2 - side),
      padding.top + 60,
      size.width - side,
      bottom,
    );
    if (bottom - middle - _touchControls >= _timeHeight + 40) {
      final time = _timeAt(size.width - side, bottom, _timeWidth(size));
      final cardHeight = (size.height * 0.12).clamp(72.0, 140.0);
      return PauseLayout._(
        PauseArrangement.tablet,
        picture: picture,
        side: side,
        scenes: Rect.fromLTRB(side, bottom - cardHeight - labelHeight, time.left - timeGap, bottom),
        time: time,
        timeShape: PauseTimeShape.end,
        extras: Offset(title, padding.top + _touchTop),
        cast: cast,
        cardHeight: cardHeight,
      );
    }
    final scenes = Rect.fromLTRB(0, middle + _touchControls + 12, size.width, bottom);
    final time = Rect.fromLTRB(title, padding.top + _touchTop, size.width - side, middle - _touchControls);
    if (size.width < 480 || scenes.height < 44 || time.height < 38) return null;
    return PauseLayout._(
      PauseArrangement.across,
      picture: picture,
      side: side,
      scenes: scenes,
      time: time,
      timeShape: time.width > 440 && time.height >= _besideHeight ? PauseTimeShape.beside : PauseTimeShape.words,
      cast: cast,
      cardHeight: math.min(scenes.height, 84),
    );
  }

  static PauseLayout? _below(Size size, EdgeInsets padding, Rect picture) {
    const gap = 14.0;
    const label = labelHeight + 2;
    final bottom = size.height - padding.bottom - _touchBottom - 24;
    // A wider film leaves more room than most. It stays empty, so that things
    // stand in the same place for both.
    final above = math.max(picture.bottom, fit(16 / 9, Offset.zero & size).bottom);
    final room = Rect.fromLTRB(0, above + gap, size.width, bottom);
    if (room.height < _smallestCard + label + 8 + _wordsHeight) return null;
    final stacked = room.height >= _smallestCard + label + 8 + _stackedHeight;
    final time = stacked ? _stackedHeight : _wordsHeight;
    final cardHeight = (room.height - label - 8 - time).clamp(_smallestCard, (size.width * 0.2).clamp(76.0, 120.0));
    final scenes = Rect.fromLTWH(0, room.top, size.width, cardHeight + label);
    return PauseLayout._(
      PauseArrangement.below,
      picture: picture,
      side: 16,
      scenes: scenes,
      time: Rect.fromLTRB(16, scenes.bottom + 8, size.width - 16, room.bottom),
      timeShape: stacked ? PauseTimeShape.stacked : PauseTimeShape.words,
      cast: room,
      cardHeight: cardHeight,
    );
  }

  /// How far up the line with the time reaches.
  double top({bool scenes = true}) => time.bottom - math.max(time.height, scenes ? labelHeight + cardHeight : 0);

  /// How far from the window's edge the title may reach when
  /// [PauseArrangement.wide]. A long one leaves room for two scenes where there
  /// are any, unless the window is so small that little of it would be left.
  double titleRoom({bool scenes = true}) {
    final free = time.left - timeGap;
    if (!scenes) return free;
    final width = time.right + side;
    return math.max(width * 0.36, free - 2 * cardOf(_widest).width - sceneGap - titleGap);
  }

  /// The largest box of [aspect] in the middle of [room].
  static Rect fit(double aspect, Rect room) {
    final width = math.min(room.width, room.height * aspect);
    return Rect.fromCenter(center: room.center, width: width, height: width / aspect);
  }

  /// A scene of [aspect], as large as one of 16 by 9 of [cardHeight].
  Size cardOf(double aspect) {
    final shape = aspect.clamp(_narrowest, _widest);
    final height = math.sqrt(cardHeight * cardHeight * (16 / 9) / shape);
    // There is nothing above it to give way.
    final fitting = arrangement == PauseArrangement.across ? math.min(height, scenes.height) : height;
    return Size((fitting * shape).floorToDouble(), fitting.floorToDouble());
  }

  @override
  bool operator ==(Object other) =>
      other is PauseLayout &&
      other.arrangement == arrangement &&
      other.picture == picture &&
      other.side == side &&
      other.scenes == scenes &&
      other.time == time &&
      other.timeShape == timeShape &&
      other.extras == extras &&
      other.cast == cast &&
      other.cardHeight == cardHeight;

  @override
  int get hashCode => Object.hash(arrangement, picture, side, scenes, time, timeShape, extras, cast, cardHeight);
}
