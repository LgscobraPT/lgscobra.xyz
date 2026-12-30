import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../media/media_item_types.dart';
import '../../media/media_kind.dart';
import '../../people/people.dart';
import '../../people/people_board.dart';
import '../../utils/formatters.dart';

/// A title in one line. Of an episode only its numbers: its name may give away
/// what happens to someone who is not there yet.
String titleInShort(MediaItem item) {
  if (item.isEpisode) {
    return toBulletedString([item.displayTitle, ?formatSeasonEpisodeLabel(item.parentIndex, item.index)]);
  }
  if (item.kind == MediaKind.track) {
    return toBulletedString([item.title ?? '', if (item.trackArtistTitle?.isNotEmpty ?? false) item.trackArtistTitle!]);
  }
  return item.displayTitle;
}

/// How far [person] is in what they watch by now, from 0 to 1; null when they
/// watch nothing.
double? progressOf(Person person, PeopleBoard board) {
  final now = person.now;
  if (now == null) return null;
  if (now.runtime <= Duration.zero) return 0;
  final position = now.positionAfter(DateTime.now().difference(board.askedAt));
  return (position.inMilliseconds / now.runtime.inMilliseconds).clamp(0.0, 1.0);
}

/// "24m left", or that it is paused; null when nobody knows how long it is.
String? timeLeftOf(NowWatching now, PeopleBoard board) {
  if (now.isPaused) return t.people.paused;
  if (now.runtime <= Duration.zero) return null;
  final left = now.runtime - now.positionAfter(DateTime.now().difference(board.askedAt));
  // Whole minutes: the page is not redrawn every second.
  return t.timePick.left(time: formatDurationTextual((left.inMinutes + 1) * Duration.millisecondsPerMinute));
}

/// What [person] is doing, or did last.
String statusOf(Person person, PeopleBoard board) {
  if (person.isPrivate && !person.isMe) return t.people.private;
  if (person.now case final now?) {
    final title = board.titleOf(now.itemId);
    if (title == null) return t.people.watchingSomething;
    final name = titleInShort(title);
    return toBulletedString([now.isMusic ? t.people.listening(title: name) : name, ?timeLeftOf(now, board)]);
  }
  if (person.latest case final latest?) {
    if (board.titleOf(latest.itemId) case final title?) {
      final name = titleInShort(title);
      return toBulletedString([
        latest.finished ? t.people.watched(title: name) : t.people.stopped(title: name),
        formatAgo(latest.at),
      ]);
    }
  }
  if (person.isOnline) return t.people.online;
  return person.lastSeen == null ? t.people.never : t.people.seen(when: formatAgo(person.lastSeen!));
}
