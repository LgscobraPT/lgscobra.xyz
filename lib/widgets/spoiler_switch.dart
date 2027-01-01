import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../focus/focusable_wrapper.dart';
import '../i18n/strings.g.dart';
import '../services/settings_service.dart';
import '../theme/aurora.dart';
import 'app_icon.dart';
import 'settings_builder.dart';

/// Turns the blur on unwatched episodes off and on, right beside the list that
/// has it. The same setting as in Settings, Appearance.
class SpoilerSwitch extends StatelessWidget {
  const SpoilerSwitch({super.key, this.focusNode, this.onNavigateUp, this.onNavigateDown});

  static const double _height = 34;

  final FocusNode? focusNode;
  final VoidCallback? onNavigateUp;
  final VoidCallback? onNavigateDown;

  @override
  Widget build(BuildContext context) {
    return SettingValueBuilder<bool>(
      pref: SettingsService.hideSpoilers,
      builder: (context, hides, _) {
        void toggle() => SettingsService.instance.write(SettingsService.hideSpoilers, !hides);
        return FocusableWrapper(
          focusNode: focusNode,
          disableScale: true,
          borderRadius: _height / 2,
          onSelect: toggle,
          onNavigateUp: onNavigateUp,
          onNavigateDown: onNavigateDown,
          child: GlassButton(
            size: _height,
            onPressed: toggle,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIcon(hides ? Symbols.visibility_rounded : Symbols.visibility_off_rounded, size: 17),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    hides ? t.spoilers.turnOff : t.spoilers.turnOn,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
