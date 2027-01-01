import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../../media/media_item.dart';
import '../../../media/media_source_info.dart';
import '../../../mpv/mpv.dart';
import '../../../services/playback_subtitle_resolver.dart';
import '../../../services/player_sync_offsets.dart';
import '../../../services/track_selection_service.dart';
import '../../../i18n/strings.g.dart';
import '../../../services/settings_service.dart';
import '../../../services/subtitle_look.dart';
import '../../../services/subtitle_scale.dart';
import '../../../tracks/track_habits.dart';
import '../../../tracks/track_words.dart';
import '../../../utils/codec_utils.dart';
import '../../../utils/formatters.dart';
import '../../../utils/track_label_builder.dart';
import '../../../widgets/overlay_sheet.dart';
import '../../settings_builder.dart';
import '../../subtitle_style_gallery.dart';
import 'player_card_page.dart';
import 'player_card_parts.dart';
import 'sheet_selection_column.dart';
import 'subtitle_search_sheet.dart';
import 'subtitle_sync_tile.dart';
import 'subtitle_style_bar.dart';
import 'sync_bar.dart';
import '../models/track_controls_state.dart';
import '../helpers/track_filter_helper.dart';

/// The card for the sound and the subtitles: which ones, and how the subtitles
/// look and run.
class TrackSheet extends StatelessWidget {
  final Player player;
  final TrackControlsState trackControlsState;

  const TrackSheet({super.key, required this.player, required this.trackControlsState});

  /// Whether there is any sound to choose.
  static bool _offersAudio(TrackControlsState state, Tracks? tracks) =>
      _usesSourceAudio(state) || TrackFilterHelper.hasMultipleTracks<AudioTrack>(tracks?.audio ?? const <AudioTrack>[]);

  static bool _usesSourceAudio(TrackControlsState state) =>
      (state.isTranscoding || state.sourceAudioTracks.any((track) => track.isExternal)) &&
      state.sourceAudioTracks.length > 1 &&
      state.onSwitchAudioStreamId != null;

  /// How wide the card wants to be: two lists need more room than one.
  static double widthFor(TrackControlsState state, Tracks? tracks) =>
      _offersAudio(state, tracks) && state.hasSubtitleControls(tracks) ? 680 : 420;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Tracks>(
      stream: player.streams.tracks,
      initialData: player.state.tracks,
      builder: (context, tracksSnapshot) {
        final tracks = tracksSnapshot.data;
        final playerAudioTracks = TrackFilterHelper.extractAndFilterTracks<AudioTrack>(tracks, (t) => t?.audio ?? []);
        final subtitleTracks = TrackFilterHelper.extractAndFilterTracks<SubtitleTrack>(
          tracks,
          (t) => t?.subtitle ?? [],
        );

        final state = trackControlsState;
        final useSourceAudio = _usesSourceAudio(state);
        final useSourceSubtitles = state.canUseSourceSubtitles;
        final showAudio = _offersAudio(state, tracks);
        final showSubtitles = state.hasSubtitleControls(tracks);

        return PlayerCardPage(
          title: showAudio && showSubtitles
              ? t.videoControls.tracksButton
              : showAudio
              ? t.videoControls.audioLabel
              : t.videoControls.subtitlesLabel,
          footer: _StartAllLikeThis.offered(context, state.metadata),
          child: StreamBuilder<TrackSelection>(
            stream: player.streams.track,
            initialData: player.state.track,
            builder: (context, selSnapshot) {
              final selection = selSnapshot.data ?? player.state.track;

              final supportsSecondary = player.supportsSecondarySubtitles;

              Widget audioColumnFor(TrackSelection sel) {
                if (useSourceAudio) {
                  return _SourceAudioColumn(
                    tracks: state.sourceAudioTracks,
                    selectedStreamId: state.selectedAudioStreamId,
                    isTranscoding: state.isTranscoding,
                    selection: sel,
                    mpvAudioTracks: tracks?.audio ?? const <AudioTrack>[],
                    onSelected: state.onSwitchAudioStreamId!,
                  );
                }
                return _AudioColumn(
                  tracks: playerAudioTracks,
                  selection: sel,
                  player: player,
                  onTrackChanged: state.onAudioTrackChanged,
                );
              }

              Widget subtitleColumnFor(TrackSelection sel) {
                if (useSourceSubtitles) {
                  return _SourceSubtitleColumn(
                    tracks: state.sourceSubtitleTracks,
                    trackControlsState: state,
                    selection: sel,
                    player: player,
                  );
                }
                return _SubtitleColumn(
                  tracks: subtitleTracks,
                  selection: sel,
                  player: player,
                  supportsSecondary: supportsSecondary,
                  trackControlsState: state,
                  sourceSidecars: state.directPlaySourceSidecars,
                );
              }

              if (showAudio && showSubtitles) {
                return PlayerCardPair(
                  startLabel: t.videoControls.audioLabel,
                  endLabel: t.videoControls.subtitlesLabel,
                  start: audioColumnFor(selection),
                  end: subtitleColumnFor(selection),
                  endFirst: true,
                );
              }

              return showAudio ? audioColumnFor(selection) : subtitleColumnFor(selection);
            },
          ),
        );
      },
    );
  }
}

/// Whether the others of its kind start as was chosen in this title.
class _StartAllLikeThis extends StatelessWidget {
  const _StartAllLikeThis({required this.item, required this.habits});

  final MediaItem item;
  final TrackHabits habits;

  /// Null while nothing was chosen in the title of [item].
  static Widget? offered(BuildContext context, MediaItem? item) {
    // Absent in tests that show the card on its own.
    final habits = context.watch<TrackHabits?>();
    if (item == null || habits == null || !habits.isOn || habits.pickFor(item) == null) return null;
    return _StartAllLikeThis(item: item, habits: habits);
  }

  @override
  Widget build(BuildContext context) {
    final pick = habits.pickFor(item);
    if (pick == null) return const SizedBox.shrink();
    final on = habits.startsAllLike(item);
    return Padding(
      padding: const EdgeInsets.fromLTRB(playerCardPadding, 0, playerCardPadding, playerCardPadding),
      child: PlayerCardTile(
        key: const ValueKey('start_all_like_this'),
        icon: Symbols.record_voice_over_rounded,
        label: pick.traits.kind.startAllLikeThis,
        value: pickInWords(pick),
        on: on,
        onTap: () => habits.startAllLike(item, !on),
      ),
    );
  }
}

class _SourceAudioColumn extends StatelessWidget {
  final List<MediaAudioTrack> tracks;
  final int? selectedStreamId;

  /// Whether the audio is baked into a server rendition rather than picked by
  /// the engine; decides which side is allowed to answer "what is playing".
  final bool isTranscoding;

  /// Engine truth (`player.streams.track`) and the raw engine audio list, used
  /// to map mpv's `aid` back onto a source row on a direct play.
  final TrackSelection selection;
  final List<AudioTrack> mpvAudioTracks;
  final Future<void> Function(int) onSelected;

  const _SourceAudioColumn({
    required this.tracks,
    required this.selectedStreamId,
    required this.isTranscoding,
    required this.selection,
    required this.mpvAudioTracks,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final selectedId = _effectiveSelectedStreamId();
    final selectedIndex = selectedId == null ? null : tracks.indexWhere((t) => t.id == selectedId);

    return SheetSelectionColumn(
      itemCount: tracks.length,
      initialIndex: selectedIndex,
      itemBuilder: (context, index, scope) {
        final track = tracks[index];
        return _TrackOption(
          key: scope.keyFor(index),
          label: track.label,
          selected: track.id == selectedId,
          onTap: () => scope.runExclusive(() => onSelected(track.id)),
        );
      },
    );
  }

  int? _effectiveSelectedStreamId() {
    final explicit = selectedStreamId;
    if (explicit != null && tracks.any((track) => track.id == explicit)) return explicit;
    // On a transcode the chosen row is baked into the rendition — mpv carries a
    // single audio track that is no particular source stream — so the server's
    // `selected` flag is the only answer that exists. On a direct play with
    // external source audio this column is still used but mpv owns the choice,
    // and that flag is the server's *request*, free to disagree with `aid`.
    if (isTranscoding) {
      for (final track in tracks) {
        if (track.selected) return track.id;
      }
      return null;
    }
    return playingSourceAudioTrack(
      selectedMpvTrack: selection.audio,
      mpvTracks: mpvAudioTracks,
      sourceTracks: tracks,
    )?.id;
  }
}

class _SourceSubtitleColumn extends StatelessWidget {
  final List<MediaSubtitleTrack> tracks;
  final TrackControlsState trackControlsState;

  /// Engine truth (`player.streams.track`), so the tick can be cross-checked
  /// against what mpv is actually playing rather than only what was requested.
  final TrackSelection selection;
  final Player player;

  const _SourceSubtitleColumn({
    required this.tracks,
    required this.player,
    required this.trackControlsState,
    required this.selection,
  });

  @override
  Widget build(BuildContext context) {
    final selectedChoice = _effectiveSelectedChoice();
    final selectedId = selectedChoice.sourceStreamId;
    final selectedIndex = selectedChoice.isOff ? 0 : tracks.indexWhere((t) => t.id == selectedId) + 1;

    return SheetSelectionColumn(
      itemCount: tracks.length + 1,
      initialIndex: selectedIndex,
      footer: _buildSubtitleFooter(
        context: context,
        player: player,
        state: trackControlsState,
        showing: !selectedChoice.isOff,
        codec: tracks.where((track) => track.id == selectedId).firstOrNull?.codec,
      ),
      itemBuilder: (context, index, scope) {
        if (index == 0) {
          return PlayerCardOption(
            key: scope.keyFor(index),
            label: t.common.off,
            selected: selectedChoice.isOff,
            onTap: () => scope.runExclusive(
              () => trackControlsState.onSwitchSubtitle!(const PlaybackSourceSubtitleChoice.off()),
            ),
          );
        }

        final track = tracks[index - 1];
        return _TrackOption(
          label: track.labelForIndex(index - 1),
          selected: track.id == selectedId,
          onTap: () => scope.runExclusive(
            () => trackControlsState.onSwitchSubtitle!(PlaybackSourceSubtitleChoice.source(track.id)),
          ),
        );
      },
    );
  }

  /// The row to tick.
  ///
  /// A requested source subtitle is not proof of a playing one: when
  /// [TrackManager] misses its resolve deadline the ladder falls through to off
  /// while the session keeps naming the track, so the picker claimed subtitles
  /// were on while mpv held `sid=no`. A source pick therefore only stands when
  /// the engine confirms it — or when there is nothing for the engine to
  /// confirm because the server burned the subtitle into the picture.
  PlaybackSourceSubtitleChoice _effectiveSelectedChoice() {
    const off = PlaybackSourceSubtitleChoice.off();
    final explicit = trackControlsState.selectedSubtitleChoice;
    if (explicit == null) return off;
    if (explicit.isOff) return explicit;
    if (!tracks.any((track) => track.id == explicit.sourceStreamId)) return off;
    if (trackControlsState.burnsSelectedSubtitle) return explicit;
    final engineSubtitle = selection.subtitle;
    return engineSubtitle != null && engineSubtitle.id != SubtitleTrack.off.id ? explicit : off;
  }
}

class _AudioColumn extends StatelessWidget {
  final List<AudioTrack> tracks;
  final TrackSelection selection;
  final Player player;
  final Function(AudioTrack)? onTrackChanged;

  const _AudioColumn({required this.tracks, required this.selection, required this.player, this.onTrackChanged});

  @override
  Widget build(BuildContext context) {
    final selectedId = selection.audio?.id ?? '';
    final selectedIndex = tracks.indexWhere((t) => t.id == selectedId);

    return SheetSelectionColumn(
      itemCount: tracks.length,
      initialIndex: selectedIndex,
      itemBuilder: (context, index, scope) {
        final track = tracks[index];
        final label = TrackLabelBuilder.audioLabel(
          title: track.title,
          language: track.language,
          codec: track.codec,
          codecProfile: track.codecProfile,
          channels: track.channelsCount,
          index: index,
        );
        return _TrackOption(
          key: scope.keyFor(index),
          label: label,
          selected: track.id == selectedId,
          onTap: () {
            player.selectAudioTrack(track);
            onTrackChanged?.call(track);
            OverlaySheetController.of(context).close();
          },
        );
      },
    );
  }
}

class _SubtitleColumn extends StatelessWidget {
  final List<SubtitleTrack> tracks;
  final TrackSelection selection;
  final Player player;
  final bool supportsSecondary;
  final TrackControlsState trackControlsState;
  final List<MediaSubtitleTrack> sourceSidecars;

  const _SubtitleColumn({
    required this.tracks,
    required this.selection,
    required this.player,
    this.supportsSecondary = false,
    required this.trackControlsState,
    this.sourceSidecars = const [],
  });

  @override
  Widget build(BuildContext context) {
    final selectedSub = selection.subtitle;
    final secondarySub = selection.secondarySubtitle;
    final isOffSelected = selectedSub == null || selectedSub.id == 'no';
    final hasSecondary = supportsSecondary && secondarySub != null;
    final selectedSourceId = trackControlsState.selectedSubtitleChoice?.sourceStreamId;
    final selectedSecondarySourceId = trackControlsState.selectedSecondarySubtitleStreamId;
    final attachedSourceSidecarIds = <int>{};
    for (final sidecar in trackControlsState.sourceSubtitleSidecars) {
      final sourceStreamId = sidecar.sourceStreamId;
      final uri = sidecar.track.uri;
      if (sourceStreamId == null || uri == null) continue;
      if (tracks.any((track) => track.isExternal && track.uri == uri)) {
        attachedSourceSidecarIds.add(sourceStreamId);
      }
    }
    final unloadedSourceSidecars = sourceSidecars
        .where(
          (track) =>
              !attachedSourceSidecarIds.contains(track.id) &&
              track.id != selectedSourceId &&
              track.id != selectedSecondarySourceId,
        )
        .toList(growable: false);

    // +1 for "Off". Source sidecars represented by native external tracks,
    // plus active source IDs awaiting native discovery, are not appended.
    final itemCount = tracks.length + unloadedSourceSidecars.length + 1;

    final selectedIndex = isOffSelected ? null : tracks.indexWhere((t) => t.id == selectedSub.id) + 1;

    return SheetSelectionColumn(
      itemCount: itemCount,
      initialIndex: selectedIndex,
      footer: _buildSubtitleFooter(
        context: context,
        player: player,
        state: trackControlsState,
        showing: !isOffSelected,
        codec: selectedSub?.codec,
      ),
      itemBuilder: (context, index, scope) {
        if (index == 0) {
          return PlayerCardOption(
            key: scope.keyFor(index),
            label: t.common.off,
            selected: isOffSelected,
            onTap: () {
              // Turning off primary also clears secondary
              if (hasSecondary) _chooseSecondary(SubtitleTrack.off);
              player.selectSubtitleTrack(SubtitleTrack.off);
              trackControlsState.onSubtitleTrackChanged?.call(SubtitleTrack.off);
              OverlaySheetController.of(context).close();
            },
            onHold: hasSecondary ? () => _chooseSecondary(SubtitleTrack.off) : null,
          );
        }

        final trackIndex = index - 1;
        if (trackIndex >= tracks.length) {
          final sourceIndex = trackIndex - tracks.length;
          final sourceTrack = unloadedSourceSidecars[sourceIndex];
          return _TrackOption(
            label: sourceTrack.labelForIndex(trackIndex),
            selected: false,
            onTap: () => scope.runExclusive(
              () => trackControlsState.onSwitchSubtitle!(PlaybackSourceSubtitleChoice.source(sourceTrack.id)),
            ),
          );
        }

        final track = tracks[trackIndex];
        final isPrimary = !isOffSelected && track.id == selectedSub.id;
        final isSecondary = hasSecondary && track.id == secondarySub.id;
        final label = TrackLabelBuilder.subtitleLabel(
          title: track.title,
          language: track.language,
          codec: track.codec,
          forced: track.isForced,
          index: trackIndex,
        );

        return _TrackOption(
          label: label,
          selected: isPrimary,
          // Numbered only while there are two.
          badge: !hasSecondary
              ? null
              : isPrimary
              ? '1'
              : isSecondary
              ? '2'
              : null,
          onTap: () {
            // If tapping a track that is currently the secondary, clear secondary first
            if (isSecondary) _chooseSecondary(SubtitleTrack.off);
            player.selectSubtitleTrack(track);
            trackControlsState.onSubtitleTrackChanged?.call(track);
            OverlaySheetController.of(context).close();
          },
          // The card stays open, so that the number is seen.
          onHold: !supportsSecondary || isPrimary
              ? null
              : () => _chooseSecondary(isSecondary ? SubtitleTrack.off : track),
        );
      },
    );
  }

  void _chooseSecondary(SubtitleTrack track) {
    player.selectSecondarySubtitleTrack(track);
    trackControlsState.onSecondarySubtitleTrackChanged?.call(track);
  }
}

class _TrackOption extends StatelessWidget {
  const _TrackOption({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badge,
    this.onHold,
  });

  final TrackLabel label;
  final bool selected;
  final String? badge;
  final VoidCallback onTap;
  final VoidCallback? onHold;

  @override
  Widget build(BuildContext context) => PlayerCardOption(
    label: label.primary,
    detail: label.secondary,
    selected: selected,
    badge: badge,
    onTap: onTap,
    onHold: onHold,
  );
}

/// Below the list of subtitles: more of them, and how the ones on show look
/// and run.
List<Widget> _buildSubtitleFooter({
  required BuildContext context,
  required Player player,
  required TrackControlsState state,
  required bool showing,
  String? codec,
}) {
  return [
    if (state.canSearchSubtitles)
      PlayerCardOption(
        icon: Symbols.search_rounded,
        label: t.videoControls.searchSubtitles,
        onTap: () {
          OverlaySheetController.of(context).push(
            builder: (_) => SubtitleSearchSheet(
              ratingKey: state.ratingKey,
              serverId: state.serverId!,
              mediaTitle: state.mediaTitle,
              onSubtitleDownloaded: state.onSubtitleDownloaded,
            ),
          );
        },
      ),
    // Subtitles that are part of the picture can be neither moved nor sized,
    // and those that are pictures themselves only moved.
    if (showing && !state.burnsSelectedSubtitle) ...[
      if (!CodecUtils.isImageSubtitleCodec(codec)) ...[
        // ExoPlayer draws subtitles that bring a look of their own as they come.
        if (player.playerType != 'exoplayer' || !CodecUtils.isStyledSubtitleCodec(codec))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SettingsBuilder(
              prefs: subtitleLookPrefs,
              builder: (_) => PlayerCardTile(
                icon: Symbols.style_rounded,
                label: t.subtitleStyles.title,
                value: subtitleLookLabel(SubtitleLook.read(SettingsService.instance)),
                opensPage: true,
                onTap: () => showSubtitleStyleBar(
                  context,
                  player: player,
                  film: state.metadata,
                  styled: CodecUtils.isStyledSubtitleCodec(codec),
                  onOpenChanged: state.onSubtitleStylesOpenChanged,
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: _SubtitleSize(player: player),
        ),
      ],
      if (state.subtitleSync case final sync? when sync.isOffered)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: SubtitleSyncTile(sync: sync),
        ),
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: ListenableBuilder(
          listenable: PlayerSyncOffsets.of(player),
          builder: (context, _) {
            final offset = PlayerSyncOffsets.of(player).subtitleMs;
            return PlayerCardTile(
              icon: Symbols.sync_rounded,
              label: t.videoSettings.subtitleTiming,
              value: formatSyncOffset(offset.toDouble()),
              changed: offset != 0,
              turn: 0.5,
              onTap: () => showSyncBar(context, player: player, state: state, isSubtitle: true),
            );
          },
        ),
      ),
    ],
  ];
}

class _SubtitleSize extends StatelessWidget {
  const _SubtitleSize({required this.player});

  final Player player;

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.instance;
    return ValueListenableBuilder<int>(
      valueListenable: settings.listenable(SettingsService.subtitleScale),
      builder: (context, percent, _) {
        void change(int next) => unawaited(SubtitleScale.change(player, settings, next));
        return PlayerCardBlock(
          icon: Symbols.format_size_rounded,
          label: t.videoSettings.subtitleSize,
          child: PlayerCardStepper(
            label: t.videoSettings.subtitleSize,
            value: '$percent%',
            onLess: percent <= SubtitleScale.smallest ? null : () => change(percent - SubtitleScale.step),
            onMore: percent >= SubtitleScale.largest ? null : () => change(percent + SubtitleScale.step),
            onReset: percent == SubtitleScale.usual ? null : () => change(SubtitleScale.usual),
          ),
        );
      },
    );
  }
}
