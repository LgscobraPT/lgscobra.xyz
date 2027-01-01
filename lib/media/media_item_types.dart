import 'media_item.dart';
import 'media_kind.dart';

/// Convenience type-check getters and spoiler helpers on [MediaItem]. These
/// give consumers a Plex-style fluent API (e.g. `item.isShow`) while keeping
/// the underlying type backend-neutral.
extension MediaItemTypes on MediaItem {
  bool get isShow => kind == MediaKind.show;
  bool get isMovie => kind == MediaKind.movie;
  bool get isSeason => kind == MediaKind.season;
  bool get isEpisode => kind == MediaKind.episode;
  bool get isTrack => kind == MediaKind.track;
  bool get isVideoContent =>
      kind == MediaKind.movie || kind == MediaKind.show || kind == MediaKind.season || kind == MediaKind.episode;

  /// Whether this episode should have spoiler protection applied.
  /// True for any episode that has not yet been marked watched, regardless of
  /// in-progress playback position (#1397). The first episode of a season is
  /// where one starts, so there is nothing before it to give away.
  bool get shouldHideSpoiler => isEpisode && !isWatched && index != 1;
}
