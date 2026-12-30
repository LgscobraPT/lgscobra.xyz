import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/server_names.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_hub.dart';

void main() {
  // Languages other than English are loaded when first needed.
  setUpAll(() => Future.wait([AppLocale.ptPt.build(), AppLocale.de.build()]));
  tearDown(() => LocaleSettings.setLocaleSync(AppLocale.en));

  String inPortuguese(String name) {
    LocaleSettings.setLocaleSync(AppLocale.ptPt);
    return serverNameInAppLanguage(name);
  }

  String inEnglish(String name) {
    LocaleSettings.setLocaleSync(AppLocale.en);
    return serverNameInAppLanguage(name);
  }

  test('common library and genre names follow the app', () {
    expect(inPortuguese('Movies'), 'Filmes');
    expect(inPortuguese('TV Shows'), 'Séries');
    expect(inPortuguese('sci-fi'), 'Ficção científica');
    expect(inEnglish('Filmes'), 'Movies');
    expect(inEnglish('Séries'), 'Shows');
    expect(inEnglish('Ação'), 'Action');
  });

  test('a name already in the language of the app stays as its owner wrote it', () {
    expect(inEnglish('Films'), 'Films');
    expect(inEnglish('Sci-Fi'), 'Sci-Fi');
    expect(inPortuguese('Fotos'), 'Fotos');
  });

  test('other names and other languages are left alone', () {
    expect(inPortuguese('Anime'), 'Anime');
    expect(inPortuguese('Friday nights'), 'Friday nights');
    LocaleSettings.setLocaleSync(AppLocale.de);
    expect(serverNameInAppLanguage('Movies'), 'Movies');
  });

  test('a genre has one common name, however the server writes it', () {
    expect(
      {
        for (final name in ['Sci-Fi', 'Science Fiction', 'Ficção científica']) commonServerName(name),
      },
      {'science fiction'},
    );
    expect(commonServerName(' Heist '), 'heist');
  });

  test('a row fetched in one language is named in the next', () {
    final own = MediaHub(
      id: 'home.recent',
      title: t.discover.recentlyAdded,
      titleBuilder: () => t.discover.recentlyAdded,
      type: 'mixed',
      items: const [],
    ).copyWith(size: 3);
    const genre = MediaHub(id: 'home.genre-1', title: 'Comedy', type: 'mixed', items: []);
    final before = own.displayTitle;
    LocaleSettings.setLocaleSync(AppLocale.ptPt);
    expect(own.displayTitle, t.discover.recentlyAdded);
    expect(own.displayTitle, isNot(before));
    expect(genre.displayTitle, 'Comédia');
  });
}
