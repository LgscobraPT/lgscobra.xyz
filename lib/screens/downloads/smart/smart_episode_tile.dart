import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/ids.dart';
import '../../../models/download_models.dart';
import '../../../providers/download_provider.dart';
import '../../../smart_downloads/smart_downloads.dart';
import '../../../theme/aurora.dart';
import '../../../theme/mono_tokens.dart';
import '../../../utils/formatters.dart';
import '../../../utils/provider_extensions.dart';
import '../../../utils/snackbar_helper.dart';
import '../../../utils/video_player_navigation.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/app_menu.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../../widgets/spoiler_veil.dart';
import 'arriving_picture.dart';
import 'smart_contents.dart';

enum _Wish { keep, delete }

/// One episode: a tap plays it once it is here.
class SmartEpisodeTile extends StatelessWidget {
  const SmartEpisodeTile({super.key, required this.episode, required this.width});

  final SmartEpisode episode;
  final double width;

  /// Room for the words below the picture.
  static double heightFor(BuildContext context, double width) =>
      width * 9 / 16 + 12 + MediaQuery.textScalerOf(context).scale(40);

  void _play(BuildContext context) =>
      unawaited(navigateToVideoPlayer(context, metadata: episode.item, isOffline: true));

  Future<void> _ask(BuildContext context) async {
    final box = context.findRenderObject()! as RenderBox;
    final smart = context.read<SmartDownloads>();
    final downloads = context.read<DownloadProvider>();
    final wish = await showAppMenu<_Wish>(
      context,
      anchorRect: box.localToGlobal(Offset.zero) & box.size,
      anchorAlignment: AppMenuAnchorAlignment.end,
      entries: [
        if (episode.isReady)
          AppMenuItem(
            value: _Wish.keep,
            icon: Symbols.bookmark_rounded,
            label: t.smartDownloads.keep,
            subtitle: t.smartDownloads.kept,
          ),
        AppMenuItem(
          value: _Wish.delete,
          icon: Symbols.delete_rounded,
          label: t.downloads.deleteDownload,
          destructive: true,
        ),
      ],
    );
    final key = episode.item.globalKey;
    switch (wish) {
      case _Wish.keep:
        await smart.keep(key);
        showMainSnackBar(t.smartDownloads.kept);
      case _Wish.delete:
        await (episode.isReady ? downloads.deleteDownload(key) : downloads.cancelDownload(key));
      case null:
    }
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final item = episode.item;
    final server = serverIdOrNull(item.serverId);
    final number = [
      if (item.parentIndex case final season?) 'S$season',
      if (item.index case final index?) 'E$index',
    ].join(' ');
    return SizedBox(
      width: width,
      child: SpoilerArea(
        item: item,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              button: episode.isReady,
              label: '$number ${item.title ?? ''}',
              child: GestureDetector(
                onTap: episode.isReady ? () => _play(context) : null,
                onLongPress: () => unawaited(_ask(context)),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(tk.radiusSm),
                  child: ColoredBox(
                    color: tk.surface,
                    child: SizedBox(
                      width: width,
                      height: width * 9 / 16,
                      child: ArrivingPicture(
                        share: episode.share,
                        child: SpoilerVeil(
                          child: OptimizedMediaImage.thumb(
                            client: context.tryGetMediaClientForServer(server),
                            imagePath: item.thumbPath ?? item.grandparentArtPath,
                            localFilePath: server == null
                                ? null
                                : context.read<DownloadProvider>().getArtworkLocalPath(server, item.thumbPath),
                            width: width,
                            height: width * 9 / 16,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: number,
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            TextSpan(text: '  ${item.title ?? ''}'),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: tk.text, fontSize: 14, height: 1.3),
                      ),
                      const SizedBox(height: 2),
                      _State(episode: episode),
                    ],
                  ),
                ),
                Builder(
                  builder: (context) => Semantics(
                    button: true,
                    label: t.downloads.options,
                    child: InkResponse(
                      radius: 20,
                      onTap: () => unawaited(_ask(context)),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(8, 2, 0, 10),
                        child: AppIcon(Symbols.more_horiz_rounded, size: 20, color: tk.textMuted),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// How far an episode is, in words.
class _State extends StatelessWidget {
  const _State({required this.episode});

  final SmartEpisode episode;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final hold = context.select<SmartDownloads, SmartHold>((smart) => smart.hold);
    final length = episode.item.durationMs;
    final text = switch (episode.download.status) {
      DownloadStatus.completed => length == null ? '' : formatDurationTextual(length),
      DownloadStatus.failed || DownloadStatus.cancelled || DownloadStatus.partial => t.smartDownloads.failed,
      _ when hold == SmartHold.wifi => t.smartDownloads.waiting,
      DownloadStatus.paused => t.smartDownloads.paused,
      DownloadStatus.downloading when episode.download.progress > 0 => '${episode.download.progress}%',
      _ => t.smartDownloads.next,
    };
    return AnimatedSwitcher(
      duration: tk.normal,
      layoutBuilder: (current, previous) =>
          Stack(alignment: AlignmentDirectional.centerStart, children: [...previous, ?current]),
      child: Row(
        // The numbers of a percentage change in place.
        key: ValueKey(episode.download.progress > 0 && !episode.isReady ? 'share' : text),
        children: [
          if (episode.isReady) ...[
            AppIcon(Symbols.check_circle_rounded, fill: 1, size: 15, color: tk.auroraMark),
            const SizedBox(width: 5),
          ],
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: tk.textMuted,
                fontSize: 13,
                height: 1.3,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
