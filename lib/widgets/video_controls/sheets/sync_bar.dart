import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../i18n/strings.g.dart';
import '../../../mpv/mpv.dart';
import '../../../services/player_sync_offsets.dart';
import '../../../services/scoped_player_prefs.dart';
import '../../../theme/mono_tokens.dart';
import '../../app_icon.dart';
import '../../growing_card.dart';
import '../../overlay_sheet.dart';
import '../models/track_controls_state.dart';
import '../widgets/sync_offset_control.dart';

/// Moves the subtitles or the sound against the picture, from a bar at the
/// top of the screen that leaves the subtitles in sight. Takes the place of
/// the card it was opened from.
void showSyncBar(
  BuildContext context, {
  required Player player,
  required TrackControlsState state,
  required bool isSubtitle,
}) {
  final controller = OverlaySheetController.maybeOf(context);
  if (controller == null) return;

  // Created here so it can be passed as the overlay's initial focus target,
  // and disposed of once the overlay is gone.
  final sliderFocusNode = FocusNode(debugLabel: 'SyncSlider');
  unawaited(
    controller
        .show<void>(
          alignment: Alignment.topCenter,
          card: const SheetCard(width: 760, dim: 0),
          initialFocusNode: sliderFocusNode,
          builder: (_) => _SyncBar(
            title: isSubtitle ? t.videoSettings.subtitleSync : t.videoSettings.audioSync,
            icon: isSubtitle ? Symbols.subtitles_rounded : Symbols.sync_rounded,
            player: player,
            propertyName: isSubtitle ? PlayerSyncOffsets.subtitleProperty : PlayerSyncOffsets.audioProperty,
            // Not from [state]: the subtitles can have moved since the card opened.
            initialOffset: isSubtitle ? PlayerSyncOffsets.of(player).subtitleMs : state.audioSyncOffset,
            sliderFocusNode: sliderFocusNode,
            onOffsetChanged: (offset) async {
              if (isSubtitle && (await state.subtitleSync?.setByHand(offset) ?? false)) return;
              await ScopedPlayerPrefs.write(
                isSubtitle ? ScopedPlayerPrefs.subtitleSyncOffset : ScopedPlayerPrefs.audioSyncOffset,
                state.metadata,
                offset,
              );
            },
          ),
        )
        .whenComplete(sliderFocusNode.dispose),
  );
}

class _SyncBar extends StatefulWidget {
  const _SyncBar({
    required this.title,
    required this.icon,
    required this.player,
    required this.propertyName,
    required this.initialOffset,
    required this.onOffsetChanged,
    required this.sliderFocusNode,
  });

  final String title;
  final IconData icon;
  final Player player;
  final String propertyName;
  final int initialOffset;
  final Future<void> Function(int offset) onOffsetChanged;
  final FocusNode sliderFocusNode;

  @override
  State<_SyncBar> createState() => _SyncBarState();
}

class _SyncBarState extends State<_SyncBar> {
  final _resetFocusNode = FocusNode(debugLabel: 'SyncResetButton');
  final _closeFocusNode = FocusNode(debugLabel: 'SyncCloseButton');

  @override
  void dispose() {
    _resetFocusNode.dispose();
    _closeFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final name = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIcon(widget.icon, color: tk.text, size: 22),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            widget.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: tk.text),
          ),
        ),
      ],
    );
    final close = CardPressable(
      label: t.common.close,
      focusNode: _closeFocusNode,
      radius: 18,
      onTap: () => OverlaySheetController.of(context).close(),
      builder: (context, lit) => AnimatedContainer(
        duration: tk.fast,
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: tk.text.withValues(alpha: lit ? 0.18 : 0.07),
        ),
        child: AppIcon(Symbols.close_rounded, color: tk.text, size: 20),
      ),
    );
    final control = SyncOffsetControl(
      player: widget.player,
      propertyName: widget.propertyName,
      initialOffset: widget.initialOffset,
      onOffsetChanged: widget.onOffsetChanged,
      sliderFocusNode: widget.sliderFocusNode,
      resetFocusNode: _resetFocusNode,
      closeFocusNode: _closeFocusNode,
    );
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth < 600
          ? Padding(
              padding: const EdgeInsets.fromLTRB(0, 12, 0, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 18, right: 12),
                    child: Row(
                      children: [
                        Expanded(child: name),
                        close,
                      ],
                    ),
                  ),
                  control,
                ],
              ),
            )
          : Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 14, 4),
              child: Row(
                children: [
                  name,
                  Expanded(child: control),
                  close,
                ],
              ),
            ),
    );
  }
}
