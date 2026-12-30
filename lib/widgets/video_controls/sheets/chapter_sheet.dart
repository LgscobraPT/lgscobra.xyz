import 'dart:async' show Stream, unawaited;
import '../../../media/ids.dart';

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_server_client.dart';
import '../../../mpv/mpv.dart';
import '../../../services/download_storage_service.dart';
import '../../../media/media_source_info.dart';
import '../../../utils/formatters.dart';
import '../../../utils/player_utils.dart';
import '../../../utils/provider_extensions.dart';
import '../../../utils/scroll_utils.dart';
import '../../../widgets/overlay_sheet.dart';
import 'player_card_page.dart';
import 'player_card_parts.dart';
import '../../optimized_media_image.dart';

/// The card with the chapters of a film.
class ChapterSheet extends StatefulWidget {
  final Player player;
  final List<MediaChapter> chapters;
  final bool chaptersLoaded;
  final bool canControl;
  final String? serverId; // Server ID for the metadata these chapters belong to
  final Future<void> Function(Duration position)? onSeekRequested;
  final Function(Duration position)? onSeekCompleted;

  const ChapterSheet({
    super.key,
    required this.player,
    required this.chapters,
    required this.chaptersLoaded,
    required this.canControl,
    this.serverId,
    this.onSeekRequested,
    this.onSeekCompleted,
  });

  @override
  State<ChapterSheet> createState() => _ChapterSheetState();
}

class _ChapterSheetState extends State<ChapterSheet> {
  final _initialScroll = InitialItemScrollController();
  late Stream<int?> _chapterIndexStream;

  @override
  void initState() {
    super.initState();
    _bindChapterIndexStream();
  }

  @override
  void didUpdateWidget(ChapterSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.player, widget.player) || !identical(oldWidget.chapters, widget.chapters)) {
      _bindChapterIndexStream();
    }
  }

  void _bindChapterIndexStream() {
    _chapterIndexStream = widget.player.streams.position
        .map((position) => MediaChapter.indexAtPosition(position, widget.chapters))
        .distinct();
  }

  @override
  void dispose() {
    _initialScroll.dispose();
    super.dispose();
  }

  Future<void> _handleChapterTap(Duration position) async {
    if (!widget.canControl) return;
    final clamped = clampSeekPosition(widget.player, position);
    await (widget.onSeekRequested ?? widget.player.seek)(clamped);
    if (mounted) {
      widget.onSeekCompleted?.call(clamped);
      OverlaySheetController.of(context).close();
    }
  }

  /// Get the media client for chapters, or null if unavailable (offline mode).
  MediaServerClient? _tryGetClientForChapters(BuildContext context) {
    return context.tryGetMediaClientForServer(serverIdOrNull(widget.serverId));
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<int?>(
      stream: _chapterIndexStream,
      initialData: MediaChapter.indexAtPosition(widget.player.state.position, widget.chapters),
      builder: (context, chapterSnapshot) {
        final currentChapterIndex = chapterSnapshot.data;
        final Widget content;
        if (!widget.chaptersLoaded) {
          content = const PlayerCardNotice.waiting();
        } else if (widget.chapters.isEmpty) {
          content = PlayerCardNotice(t.videoControls.noChaptersAvailable);
        } else {
          _initialScroll.maybeScrollTo(currentChapterIndex);

          content = ListView.builder(
            shrinkWrap: true,
            controller: _initialScroll.controller,
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            itemCount: widget.chapters.length,
            itemBuilder: (context, index) {
              final chapter = widget.chapters[index];
              final isCurrent = currentChapterIndex == index;
              return PlayerCardOption(
                key: index == 0 ? _initialScroll.firstItemKey : null,
                leading: chapter.thumb == null ? null : _buildPicture(context, chapter, isCurrent: isCurrent),
                label: chapter.label,
                detail: formatDurationTimestamp(chapter.startTime),
                selected: isCurrent,
                onTap: widget.canControl ? () => unawaited(_handleChapterTap(chapter.startTime)) : null,
              );
            },
          );
        }

        return PlayerCardPage(title: t.videoControls.chapters, child: content);
      },
    );
  }

  Widget _buildPicture(BuildContext context, MediaChapter chapter, {required bool isCurrent}) {
    final thumbnail = OptimizedMediaImage.thumb(
      client: _tryGetClientForChapters(context),
      imagePath: chapter.thumb,
      localFilePath: widget.serverId == null
          ? null
          : DownloadStorageService.instance.getArtworkPathSync(ServerId(widget.serverId!), chapter.thumb!),
      width: PlayerCardPicture.width,
      height: PlayerCardPicture.height,
      fit: BoxFit.cover,
      errorWidget: (context, url, error) => const PlayerCardPictureMissing(),
    );
    if (!isCurrent) return PlayerCardPicture(thumbnail: thumbnail);
    final start = chapter.startTime;
    final length = (chapter.endTime ?? widget.player.state.duration) - start;
    if (length <= Duration.zero) return PlayerCardPicture(thumbnail: thumbnail);
    // How far into the chapter the film is.
    return StreamBuilder<Duration>(
      stream: widget.player.streams.position,
      initialData: widget.player.state.position,
      builder: (context, snapshot) => PlayerCardPicture(
        thumbnail: thumbnail,
        progress: ((snapshot.data ?? start) - start).inMilliseconds / length.inMilliseconds,
      ),
    );
  }
}
