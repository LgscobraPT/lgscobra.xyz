import '../i18n/strings.g.dart';
import '../utils/language_codes.dart';
import 'track_learning.dart';
import 'track_taste.dart';

extension TitleKindWords on TitleKind {
  String get words => switch (this) {
    TitleKind.anime => t.trackHabits.kinds.anime,
    TitleKind.animation => t.trackHabits.kinds.animation,
    TitleKind.movie => t.trackHabits.kinds.movie,
    TitleKind.series => t.trackHabits.kinds.series,
  };

  String get startAllLikeThis => switch (this) {
    TitleKind.anime => t.trackHabits.everyOne.anime,
    TitleKind.animation => t.trackHabits.everyOne.animation,
    TitleKind.movie => t.trackHabits.everyOne.movie,
    TitleKind.series => t.trackHabits.everyOne.series,
  };
}

/// The name of a language as it is said inside a sentence.
String languageInWords(String language, [String? region]) {
  return switch ((language, region)) {
    ('pt', 'BR') => t.trackHabits.languages.ptBR,
    ('pt', 'PT') => t.trackHabits.languages.ptPT,
    ('es', '419') => t.trackHabits.languages.es419,
    ('es', 'ES') => t.trackHabits.languages.esES,
    ('ar', _) => t.trackHabits.languages.ar,
    ('bg', _) => t.trackHabits.languages.bg,
    ('ca', _) => t.trackHabits.languages.ca,
    ('cs', _) => t.trackHabits.languages.cs,
    ('da', _) => t.trackHabits.languages.da,
    ('de', _) => t.trackHabits.languages.de,
    ('el', _) => t.trackHabits.languages.el,
    ('en', _) => t.trackHabits.languages.en,
    ('es', _) => t.trackHabits.languages.es,
    ('fi', _) => t.trackHabits.languages.fi,
    ('fr', _) => t.trackHabits.languages.fr,
    ('he', _) => t.trackHabits.languages.he,
    ('hi', _) => t.trackHabits.languages.hi,
    ('hr', _) => t.trackHabits.languages.hr,
    ('hu', _) => t.trackHabits.languages.hu,
    ('id', _) => t.trackHabits.languages.id,
    ('it', _) => t.trackHabits.languages.it,
    ('ja', _) => t.trackHabits.languages.ja,
    ('ko', _) => t.trackHabits.languages.ko,
    ('nl', _) => t.trackHabits.languages.nl,
    ('no' || 'nb' || 'nn', _) => t.trackHabits.languages.no,
    ('pl', _) => t.trackHabits.languages.pl,
    ('pt', _) => t.trackHabits.languages.pt,
    ('ro', _) => t.trackHabits.languages.ro,
    ('ru', _) => t.trackHabits.languages.ru,
    ('sv', _) => t.trackHabits.languages.sv,
    ('th', _) => t.trackHabits.languages.th,
    ('tr', _) => t.trackHabits.languages.tr,
    ('uk', _) => t.trackHabits.languages.uk,
    ('vi', _) => t.trackHabits.languages.vi,
    ('zh', _) => t.trackHabits.languages.zh,
    _ => LanguageCodes.getLanguageName(language) ?? language.toUpperCase(),
  };
}

/// What a language calls itself.
String? ownNameOf(String language) => const {
  'ar': 'العربية',
  'cs': 'Čeština',
  'da': 'Dansk',
  'de': 'Deutsch',
  'el': 'Ελληνικά',
  'en': 'English',
  'es': 'Español',
  'fi': 'Suomi',
  'fr': 'Français',
  'he': 'עברית',
  'hi': 'हिन्दी',
  'hu': 'Magyar',
  'it': 'Italiano',
  'ja': '日本語',
  'ko': '한국어',
  'nl': 'Nederlands',
  'no': 'Norsk',
  'pl': 'Polski',
  'pt': 'Português',
  'ro': 'Română',
  'ru': 'Русский',
  'sv': 'Svenska',
  'th': 'ไทย',
  'tr': 'Türkçe',
  'uk': 'Українська',
  'zh': '中文',
}[language];

extension TrackTasteWords on TrackTaste {
  /// On its own, as a heading.
  String get asSound => isOriginal ? t.trackHabits.original : _opening(languageInWords(language, region));

  String get asSubtitles => isOff
      ? t.trackHabits.subtitlesNone
      : isSigns
      ? t.trackHabits.subtitlesSigns
      : _opening(t.trackHabits.subtitles(language: languageInWords(language, region)));
}

/// "Anime in Japanese with Portuguese subtitles", as far as it is known.
String habitInWords(TitleKind kind, KindHabit habit) {
  final audio = habit.audio;
  final subtitle = habit.subtitle;
  return [
    if (audio == null)
      kind.words
    else if (audio.isOriginal)
      t.trackHabits.heardOriginal(kind: kind.words)
    else
      t.trackHabits.heardIn(kind: kind.words, language: languageInWords(audio.language, audio.region)),
    if (subtitle != null)
      subtitle.isOff
          ? t.trackHabits.readNone
          : subtitle.isSigns
          ? t.trackHabits.readSigns
          : t.trackHabits.readIn(language: languageInWords(subtitle.language, subtitle.region)),
  ].join(' ');
}

/// What was chosen in one title: "Japanese · Portuguese subtitles".
String pickInWords(TrackPick pick) => [?pick.meantAudio?.asSound, ?pick.meantSubtitle?.asSubtitles].join(' · ');

/// Where a habit comes from, or null where nothing was learned.
String? habitSource(KindHabit habit) => habit.isSettled
    ? t.trackHabits.settled
    : switch (habit.learnedFrom) {
        [] => null,
        [final first] => t.trackHabits.learnedFrom.one(first: first),
        [final first, final second] => t.trackHabits.learnedFrom.two(first: first, second: second),
        [final first, final second, ...final more] => t.trackHabits.learnedFrom.more(
          first: first,
          second: second,
          n: more.length,
        ),
      };

String _opening(String words) => words.isEmpty ? words : '${words[0].toUpperCase()}${words.substring(1)}';
