import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../models/download_models.dart';
import '../../../providers/download_provider.dart';
import '../../../smart_downloads/smart_downloads.dart';
import '../../../utils/formatters.dart';

/// An episode that came by itself, or is about to.
@immutable
class SmartEpisode {
  const SmartEpisode({required this.item, required this.download, required this.bytes});

  final MediaItem item;
  final DownloadProgress download;
  final int bytes;

  bool get isReady => download.status == DownloadStatus.completed;

  /// How much of it is here, from 0 to 1.
  double get share => isReady ? 1 : download.progressPercent.clamp(0, 1).toDouble();
}

typedef SmartRow = ({SmartSeries series, List<SmartEpisode> episodes});

/// What the smart downloads amount to right now.
@immutable
class SmartContents {
  const SmartContents({required this.rows});

  /// The series watched last first, in each the episodes in their order.
  final List<SmartRow> rows;

  Iterable<SmartEpisode> get episodes => rows.expand((row) => row.episodes);

  Iterable<SmartEpisode> get ready => episodes.where((episode) => episode.isReady);

  bool get isEmpty => rows.isEmpty;

  /// What they take on the device by now.
  int get bytes => episodes.fold(0, (sum, episode) => sum + (episode.bytes * episode.share).round());

  /// What there is to say of them first, and what after that.
  (String head, String? under) textFor(SmartDownloads smart) {
    if (ready.isNotEmpty) {
      final length = ready.fold(0, (sum, episode) => sum + (episode.item.durationMs ?? 0));
      return (
        t.smartDownloads.ready(n: ready.length),
        length == 0 ? null : t.smartDownloads.time(time: formatDurationTextual(length)),
      );
    }
    if (!isEmpty || smart.hold == SmartHold.wifi) return (t.smartDownloads.coming, null);
    if (!smart.checked && smart.hold == SmartHold.nothing) return (t.smartDownloads.looking, null);
    return (t.smartDownloads.nothing, t.smartDownloads.nothingHint);
  }

  /// Rebuilds [context] when any of it changes.
  static SmartContents watch(BuildContext context) =>
      of(context.watch<SmartDownloads>(), context.watch<DownloadProvider>());

  static SmartContents of(SmartDownloads smart, DownloadProvider downloads) {
    final bySeries = <String, List<SmartEpisode>>{};
    for (final MapEntry(:key, value: held) in smart.held.entries) {
      final item = downloads.getMetadata(key);
      final download = downloads.getProgress(key);
      if (item == null || download == null) continue;
      // It goes with the next look at the server.
      if (item.isWatched && !item.hasActiveProgress) continue;
      (bySeries[held.seriesId] ??= []).add(SmartEpisode(item: item, download: download, bytes: held.bytes));
    }
    final known = {for (final one in smart.series) one.id: one};
    return SmartContents(
      rows: [
        for (final id in {...known.keys, ...bySeries.keys})
          if (bySeries[id] case final episodes?)
            (
              series:
                  known[id] ??
                  SmartSeries(id: id, title: episodes.first.item.grandparentTitle ?? t.downloads.unknownShow),
              episodes: episodes..sort(_inOrder),
            ),
      ],
    );
  }

  static int _inOrder(SmartEpisode a, SmartEpisode b) {
    final bySeason = (a.item.parentIndex ?? 0).compareTo(b.item.parentIndex ?? 0);
    return bySeason != 0 ? bySeason : (a.item.index ?? 0).compareTo(b.item.index ?? 0);
  }
}
