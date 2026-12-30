import 'package:flutter/material.dart';
import '../../../media/ids.dart';
import 'package:provider/provider.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_item_labels.dart';
import '../../../media/media_item_types.dart';
import '../../../providers/playback_state_provider.dart';
import '../../../services/settings_service.dart';
import '../../../utils/provider_extensions.dart';
import '../../../utils/scroll_utils.dart';
import '../../../widgets/overlay_sheet.dart';
import '../../../widgets/settings_builder.dart';
import 'player_card_page.dart';
import 'player_card_parts.dart';
import '../../optimized_media_image.dart';

/// The card with what plays now and next.
class QueueSheet extends StatefulWidget {
  final Function(MediaItem) onItemSelected;

  const QueueSheet({super.key, required this.onItemSelected});

  @override
  State<QueueSheet> createState() => _QueueSheetState();
}

class _QueueSheetState extends State<QueueSheet> {
  final _initialScroll = InitialItemScrollController();

  @override
  void dispose() {
    _initialScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SettingValueBuilder<bool>(
      pref: SettingsService.hideSpoilers,
      builder: (context, hideSpoilers, _) => Consumer<PlaybackStateProvider>(
        builder: (context, playbackState, _) {
          final items = playbackState.loadedItems;
          final currentItemID = playbackState.currentPlayQueueItemID;

          final Widget content;
          if (items.isEmpty) {
            content = PlayerCardNotice(t.videoControls.noQueueItems);
          } else {
            final currentIndex = items.indexWhere((item) => playbackState.playQueueItemIdFor(item) == currentItemID);
            _initialScroll.maybeScrollTo(currentIndex);

            content = ListView.builder(
              shrinkWrap: true,
              controller: _initialScroll.controller,
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
              itemCount: items.length,
              itemBuilder: (context, index) {
                final item = items[index];
                return PlayerCardOption(
                  key: index == 0 ? _initialScroll.firstItemKey : null,
                  leading: item.thumbPath == null ? null : _buildPicture(context, item, hideSpoilers: hideSpoilers),
                  label: item.title ?? '',
                  detail: formatQueueItemSubtitle(item),
                  selected: index == currentIndex,
                  onTap: () {
                    widget.onItemSelected(item);
                    OverlaySheetController.of(context).close();
                  },
                );
              },
            );
          }

          return PlayerCardPage(title: t.videoControls.queue, child: content);
        },
      ),
    );
  }

  Widget _buildPicture(BuildContext context, MediaItem item, {required bool hideSpoilers}) {
    return PlayerCardPicture(
      blurred: hideSpoilers && item.shouldHideSpoiler,
      thumbnail: OptimizedMediaImage.thumb(
        // May fail in offline mode.
        client: context.tryGetMediaClientForServer(serverIdOrNull(item.serverId)),
        imagePath: item.thumbPath,
        width: PlayerCardPicture.width,
        height: PlayerCardPicture.height,
        fit: BoxFit.cover,
        errorWidget: (context, url, error) => const PlayerCardPictureMissing(),
      ),
    );
  }
}
