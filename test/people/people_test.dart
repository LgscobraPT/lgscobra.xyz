import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/people/people.dart';
import 'package:plezy/profiles/avatar_gallery.dart';
import 'package:plezy/profiles/famous_faces.dart';
import 'package:plezy/utils/formatters.dart';

const _base = 'https://media.test';

void main() {
  setUp(() => LocaleSettings.setLocaleSync(AppLocale.en));

  Person person(Map<String, dynamic> more) => Person.fromJson({'Id': 'a1', 'Name': 'Rita', ...more}, baseUrl: _base)!;

  test('a person as the server tells of them', () {
    final rita = person({
      'Online': true,
      'LastSeen': '2026-12-30T12:00:00Z',
      'Now': {
        'ItemId': 'e6',
        'Type': 'Episode',
        'PositionTicks': 6000000000,
        'RunTimeTicks': 27000000000,
        'Paused': false,
      },
      'Latest': {'ItemId': 'e5', 'Finished': true, 'At': '2026-12-29T20:00:00Z'},
    });
    expect(rita.isPrivate, isFalse);
    expect(rita.isMe, isFalse);
    expect(rita.lastSeen, DateTime.utc(2026, 12, 30, 12).toLocal());
    expect(rita.now!.position, const Duration(minutes: 10));
    expect(rita.now!.positionAfter(const Duration(minutes: 5)), const Duration(minutes: 15));
    expect(
      rita.now!.positionAfter(const Duration(hours: 5)),
      const Duration(minutes: 45),
      reason: 'no longer than it is',
    );
    expect(rita.latest!.finished, isTrue);
  });

  test('the scene at the top of a page', () {
    final scene = person({
      'Banner': {'ItemId': 'f1', 'AtMs': 61000, 'Focus': 25},
    }).banner!;
    expect((scene.itemId, scene.at, scene.focus), ('f1', const Duration(seconds: 61), 0.25));
    expect(person(const {}).banner, isNull);
    expect(person({'Banner': 'f1'}).banner, isNull);
    expect(
      person({
        'Banner': {'ItemId': 'f1', 'AtMs': -1},
      }).banner,
      isNull,
    );
  });

  test('the owner is who the server says it is', () {
    expect(person({'Name': 'Lgscobra'}).isOwner, isFalse);
    expect(person({'Owner': true}).isOwner, isTrue);
  });

  test('nothing moves on while it is paused', () {
    final now = NowWatching.fromJson({'ItemId': 'f', 'PositionTicks': 600000000, 'Paused': true})!;
    expect(now.positionAfter(const Duration(hours: 1)), const Duration(minutes: 1));
  });

  test('a private person is a name and a picture', () {
    final hidden = person({'Private': true, 'AccountPicture': 'tag'});
    expect(hidden.isPrivate, isTrue);
    expect(hidden.now, isNull);
    expect(hidden.latest, isNull);
    expect(hidden.picture, startsWith('$_base/'));
  });

  test('a picture from elsewhere is never opened', () {
    expect(person({'Avatar': 'https://elsewhere.test/me.png'}).picture, isNull);
    expect(person({'Avatar': '$_base.elsewhere.test/me.png'}).picture, isNull);
    expect(person({'Avatar': '$_base/me.png'}).picture, '$_base/me.png');
    const character = '${AvatarGallery.charactersFrom}large/b1.png';
    expect(person({'Avatar': character}).picture, character);
    expect(person({'Avatar': FamousFaces.films.first.value}).picture, FamousFaces.films.first.value);
    expect(person({'Avatar': 'https://s4.anilist.co/file/anilistcdn/user/me.png'}).picture, isNull);
    expect(person({'Photo': 'a b'}).picture, '$_base/Lgscobra/People/a1/Photo?tag=a+b');
  });

  test('what is no person is left out', () {
    expect(Person.fromJson(null, baseUrl: _base), isNull);
    expect(Person.fromJson({'Name': 'No id'}, baseUrl: _base), isNull);
    expect(PersonProfile.fromJson({'Totals': <String, Object>{}}, baseUrl: _base), isNull);
  });

  test('a profile page', () {
    final profile = PersonProfile.fromJson({
      'Person': {'Id': 'a1', 'Name': 'Rita'},
      'Totals': {'WatchedTicks': 936000000000, 'WeekTicks': 72000000000, 'Films': 5, 'Episodes': 26},
      'Series': [
        {
          'SeriesId': 's',
          'EpisodeId': 'e',
          'Season': 1,
          'Number': 6,
          'Progress': 0.5,
          'Seen': 5,
          'Episodes': 16,
          'Seasons': [1, 2],
          'Marks': ['11111', '000'],
          'Mine': ['11000', '000'],
        },
        {'SeriesId': 'no episode'},
      ],
      'Recent': [
        {'ItemId': 'f', 'Finished': false, 'At': '2026-12-29T20:00:00Z'},
      ],
      'Favorites': ['f'],
      'Genres': [
        {'Name': 'Crime', 'WatchedTicks': 36000000000},
      ],
      'Shared': {
        'ItemIds': ['f'],
      },
      'Since': '2026-11-02T20:00:00Z',
      'Badges': '{"night-owl":[1]}',
    }, baseUrl: _base)!;
    expect(profile.watched, const Duration(hours: 26));
    expect(profile.thisWeek, const Duration(hours: 2));
    expect((profile.films, profile.episodes), (5, 26));
    expect(profile.series.single.seasons.map((season) => season.seen.length), [5, 3]);
    expect(profile.series.single.mySeen, 2);
    expect(profile.series.single.isComplete, isFalse);
    expect(profile.recent.single.itemId, 'f');
    expect(profile.genres.single.watched, const Duration(hours: 1));
    expect(profile.shared, ['f']);
    expect(profile.badges, '{"night-owl":[1]}');
    expect(profile.isEmpty, isFalse);
  });

  test('an older add-on says less, and that is no reason to fail', () {
    final profile = PersonProfile.fromJson({
      'Person': {'Id': 'a1', 'Name': 'Rita'},
      'Series': [
        {'SeriesId': 's', 'EpisodeId': 'e', 'Season': 1, 'Number': 6, 'Seen': 5, 'Episodes': 16},
        // Marks that do not go with the seasons are none.
        {
          'SeriesId': 't',
          'EpisodeId': 'e',
          'Seasons': [1, 2],
          'Marks': ['1'],
        },
      ],
    }, baseUrl: _base)!;
    expect(profile.series.map((place) => place.seasons), everyElement(isEmpty));
    expect(profile.series.first.mySeen, isNull);
    expect(profile.days, isEmpty);
    expect(profile.hours, isEmpty);
    expect(profile.alike, isNull);
  });

  test('how long ago, in the largest unit alone', () {
    final now = DateTime(2026, 12, 30, 15);
    String ago(Duration past) => formatAgo(now.subtract(past), now: now);
    expect(ago(const Duration(seconds: 20)), 'just now');
    expect(ago(const Duration(minutes: 5, seconds: 40)), '5min ago');
    expect(ago(const Duration(hours: 2, minutes: 50)), '2h ago');
    expect(ago(const Duration(days: 3, hours: 5)), '3d ago');
    expect(ago(const Duration(days: 30)), isNot(contains('ago')));
  });
}
