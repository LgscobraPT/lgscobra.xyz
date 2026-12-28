import 'package:flutter/widgets.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../i18n/strings.g.dart';

IconData boxFitModeIcon(int mode) => switch (mode) {
  1 => Symbols.aspect_ratio_rounded, // cover (fill screen)
  2 => Symbols.settings_overscan_rounded, // fill (stretch)
  _ => Symbols.fit_screen_rounded, // contain (letterbox)
};

String boxFitModeLabel(int mode) => switch (mode) {
  1 => t.videoControls.fillScreen,
  2 => t.videoControls.stretch,
  _ => t.videoControls.letterbox,
};
