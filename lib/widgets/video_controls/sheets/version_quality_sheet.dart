import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_version.dart';
import '../../../models/transcode_quality_preset.dart';
import '../../../utils/quality_preset_labels.dart';
import '../../../widgets/overlay_sheet.dart';
import 'player_card_parts.dart';
import 'sheet_selection_column.dart';

String versionQualityPickerTitle({required bool showVersions, required bool showQuality}) {
  return showQuality
      ? (showVersions ? t.videoControls.versionQualityButton : t.videoControls.qualityColumnHeader)
      : t.videoControls.versionColumnHeader;
}

/// Combined picker for selecting the media [version] (left) and transcode
/// [quality] preset (right). The version column is hidden when there is only
/// one version so the quality list gets the full width. If the server doesn't
/// support video transcoding, the quality column is hidden entirely.
class VersionQualityPicker extends StatelessWidget {
  final List<MediaVersion> availableVersions;
  final int selectedMediaIndex;
  final TranscodeQualityPreset selectedQualityPreset;
  final bool serverSupportsTranscoding;
  final int? sourceDurationMs;
  final ValueChanged<int> onVersionSelected;
  final ValueChanged<TranscodeQualityPreset> onQualitySelected;

  const VersionQualityPicker({
    super.key,
    required this.availableVersions,
    required this.selectedMediaIndex,
    required this.selectedQualityPreset,
    required this.serverSupportsTranscoding,
    required this.onVersionSelected,
    required this.onQualitySelected,
    this.sourceDurationMs,
  });

  @override
  Widget build(BuildContext context) {
    final showVersions = availableVersions.length > 1;
    final showQuality = serverSupportsTranscoding;

    final qualityColumn = _QualityColumn(
      selected: selectedQualityPreset,
      enabledForTranscoding: serverSupportsTranscoding,
      sourceBitrateKbps: _sourceBitrateKbps(),
      sourceDurationMs: sourceDurationMs,
      sourceSizeBytes: _sourceSizeBytes(),
      onSelected: (preset) {
        OverlaySheetController.of(context).close();
        onQualitySelected(preset);
      },
    );

    final versionColumn = _VersionColumn(
      versions: availableVersions,
      selectedIndex: selectedMediaIndex,
      onSelected: (index) {
        OverlaySheetController.of(context).close();
        onVersionSelected(index);
      },
    );

    if (showVersions && showQuality) {
      return PlayerCardPair(
        startLabel: t.videoControls.versionColumnHeader,
        endLabel: t.videoControls.qualityColumnHeader,
        start: versionColumn,
        end: qualityColumn,
      );
    } else if (showVersions) {
      return versionColumn;
    } else {
      return qualityColumn;
    }
  }

  int? _sourceBitrateKbps() {
    if (selectedMediaIndex < 0 || selectedMediaIndex >= availableVersions.length) {
      return null;
    }
    final b = availableVersions[selectedMediaIndex].bitrate;
    if (b == null || b <= 0) return null;
    return b;
  }

  int? _sourceSizeBytes() {
    if (selectedMediaIndex < 0 || selectedMediaIndex >= availableVersions.length) {
      return null;
    }
    final parts = availableVersions[selectedMediaIndex].parts;
    if (parts.isEmpty) return null;
    var total = 0;
    for (final p in parts) {
      final s = p.sizeBytes;
      if (s == null || s <= 0) return null;
      total += s;
    }
    return total > 0 ? total : null;
  }
}

class _VersionColumn extends StatelessWidget {
  final List<MediaVersion> versions;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  const _VersionColumn({required this.versions, required this.selectedIndex, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    return SheetSelectionColumn(
      itemCount: versions.length,
      initialIndex: selectedIndex,
      itemBuilder: (context, index, scope) {
        final version = versions[index];
        final isSelected = index == selectedIndex;
        return PlayerCardOption(
          key: scope.keyFor(index),
          label: version.displayLabel,
          selected: isSelected,
          onTap: () => onSelected(index),
        );
      },
    );
  }
}

class _QualityColumn extends StatelessWidget {
  final TranscodeQualityPreset selected;
  final bool enabledForTranscoding;
  final int? sourceBitrateKbps;
  final int? sourceDurationMs;
  final int? sourceSizeBytes;
  final ValueChanged<TranscodeQualityPreset> onSelected;

  const _QualityColumn({
    required this.selected,
    required this.enabledForTranscoding,
    required this.sourceBitrateKbps,
    required this.sourceDurationMs,
    required this.sourceSizeBytes,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final presets = TranscodeQualityPreset.displayOrder;

    return SheetSelectionColumn(
      itemCount: presets.length,
      initialIndex: presets.indexOf(selected),
      itemBuilder: (context, index, scope) {
        final preset = presets[index];
        final isSelected = preset == selected;
        final isOriginal = preset.isOriginal;
        final enabled = isOriginal || enabledForTranscoding;

        final note = qualityPresetSizeEstimate(
          preset: preset,
          sourceBitrateKbps: sourceBitrateKbps,
          sourceDurationMs: sourceDurationMs,
          sourceSizeBytes: sourceSizeBytes,
        );

        return PlayerCardOption(
          key: scope.keyFor(index),
          label: qualityPresetLabel(preset, sourceBitrateKbps: sourceBitrateKbps),
          note: note,
          selected: isSelected,
          onTap: enabled ? () => onSelected(preset) : null,
        );
      },
    );
  }
}
