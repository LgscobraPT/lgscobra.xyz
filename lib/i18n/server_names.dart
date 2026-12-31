import 'strings.g.dart';

/// The first of each list is the one that is shown; the others are further
/// ways servers write it.
typedef _Name = ({List<String> en, List<String> pt});

const List<_Name> _names = [
  // Libraries
  (en: ['Movies', 'Films'], pt: ['Filmes']),
  (en: ['Shows', 'TV Shows', 'Series', 'TV Series', 'TV'], pt: ['Séries', 'Programas de TV']),
  (en: ['Music'], pt: ['Música', 'Músicas']),
  (en: ['Collections'], pt: ['Coleções']),
  (en: ['Books'], pt: ['Livros']),
  (en: ['Photos'], pt: ['Fotografias', 'Fotos']),
  (en: ['Home Videos'], pt: ['Vídeos caseiros']),
  // Genres
  (en: ['Action'], pt: ['Ação']),
  (en: ['Action & Adventure', 'Action and Adventure', 'Action/Adventure'], pt: ['Ação e aventura', 'Ação & aventura']),
  (en: ['Adventure'], pt: ['Aventura']),
  (en: ['Animation'], pt: ['Animação']),
  (en: ['Biography'], pt: ['Biografia']),
  (en: ['Comedy'], pt: ['Comédia']),
  (en: ['Documentary'], pt: ['Documentário']),
  (en: ['Family'], pt: ['Família']),
  (en: ['Fantasy'], pt: ['Fantasia']),
  (en: ['Food'], pt: ['Culinária']),
  (en: ['Game Show'], pt: ['Concurso']),
  (en: ['History', 'Historical'], pt: ['História', 'Histórico']),
  (en: ['Horror'], pt: ['Terror']),
  (en: ['Kids', 'Children'], pt: ['Infantil', 'Crianças']),
  (en: ['Martial Arts'], pt: ['Artes marciais']),
  (en: ['Mini-Series', 'Miniseries'], pt: ['Minissérie']),
  (en: ['Mystery'], pt: ['Mistério']),
  (en: ['News'], pt: ['Notícias']),
  (en: ['Psychological'], pt: ['Psicológico']),
  (en: ['Reality'], pt: ['Reality show']),
  (en: ['School'], pt: ['Escola']),
  (en: ['Science Fiction', 'Sci-Fi', 'SciFi'], pt: ['Ficção científica']),
  (en: ['Sci-Fi & Fantasy', 'Science Fiction & Fantasy'], pt: ['Ficção científica e fantasia', 'Sci-fi e fantasia']),
  (en: ['Short'], pt: ['Curta-metragem']),
  (en: ['Slice of Life'], pt: ['Dia a dia']),
  (en: ['Soap', 'Soap Opera'], pt: ['Telenovela']),
  (en: ['Sport', 'Sports'], pt: ['Desporto']),
  (en: ['Supernatural'], pt: ['Sobrenatural']),
  (en: ['Travel'], pt: ['Viagens']),
  (en: ['TV Movie'], pt: ['Telefilme', 'Cinema TV']),
  (en: ['War'], pt: ['Guerra']),
  (en: ['War & Politics'], pt: ['Guerra e política']),
];

final Map<String, String> _toPortuguese = _table(from: (name) => name.en, to: (name) => name.pt);
final Map<String, String> _toEnglish = _table(from: (name) => name.pt, to: (name) => name.en);

Map<String, String> _table({
  required List<String> Function(_Name name) from,
  required List<String> Function(_Name name) to,
}) => {
  for (final name in _names)
    for (final word in from(name)) word.toLowerCase(): to(name).first,
};

final Map<String, String> _common = {
  for (final name in _names)
    for (final word in name.en.followedBy(name.pt)) word.toLowerCase(): name.en.first.toLowerCase(),
};

/// Every way servers write a genre, in lower case, with its common English
/// name. Libraries, which stand first in the list, are none.
final Map<String, String> knownServerGenres = {
  for (final name in _names.skipWhile((name) => name.en.first != 'Action'))
    for (final word in name.en.followedBy(name.pt)) word.toLowerCase(): name.en.first.toLowerCase(),
};

/// One name for a genre whichever way the server writes it: its common English
/// name in lower case, or [name] itself when it is not a known one.
String commonServerName(String name) {
  final word = name.trim().toLowerCase();
  return _common[word] ?? word;
}

/// A library or genre name in the language of the app. The server knows them in
/// one language only, whichever its owner uses. A name that is not a common
/// word, or an app in a third language, keeps it as it is.
String serverNameInAppLanguage(String name) {
  final table = switch (LocaleSettings.currentLocale) {
    AppLocale.en => _toEnglish,
    AppLocale.pt || AppLocale.ptPt => _toPortuguese,
    _ => null,
  };
  return table?[name.trim().toLowerCase()] ?? name;
}
