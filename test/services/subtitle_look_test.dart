import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/models/subtitle_style.dart';
import 'package:plezy/mpv/font_loader.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/subtitle_look.dart';

import '../test_helpers/prefs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SettingsService settings;

  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    settings = await SettingsService.getInstance();
  });

  Map<String, String> words(SubtitleLook look) => {for (final (name, value) in look.properties) name: value};

  test('who never chose a style keeps the look the app always had', () {
    final look = SubtitleLook.read(settings);

    expect(look, SubtitleLook.of(SubtitleStyle.classic));
    expect(look.adjusted, isFalse);
    expect(words(look), {
      'sub-font': SubtitleFontLoader.fontName,
      'sub-color': '#FFFFFF',
      'sub-border-size': '3',
      'sub-border-color': '#000000',
      'sub-bold': 'no',
      'sub-italic': 'no',
      'sub-spacing': '0.0',
      'sub-blur': '0.0',
      'sub-back-color': '#00000000',
      'sub-shadow-offset': '0.0',
      'sub-border-style': 'outline-and-shadow',
    });
  });

  test('every style comes back from the settings as it was chosen', () async {
    for (final style in SubtitleStyle.values) {
      await SubtitleLook.of(style).choose(settings);
      expect(SubtitleLook.read(settings), SubtitleLook.of(style), reason: style.name);
      expect(SubtitleLook.ownIn(settings), isNull, reason: 'nothing was set by hand');
    }
  });

  test('every style names the same properties, so none is left from the one before', () {
    final names = words(SubtitleLook.of(SubtitleStyle.classic)).keys.toSet();
    for (final style in SubtitleStyle.values) {
      expect(words(SubtitleLook.of(style)).keys.toSet(), names, reason: style.name);
    }
  });

  test('a plate takes the place of outline and shadow', () {
    final plate = words(SubtitleLook.of(SubtitleStyle.clear));
    expect(plate['sub-border-style'], 'background-box');
    expect(plate['sub-back-color'], '#CC000000');
    expect(double.parse(plate['sub-shadow-offset']!), SubtitleLook.boxPadding);

    final shadow = words(SubtitleLook.of(SubtitleStyle.arcade));
    expect(shadow['sub-border-style'], 'outline-and-shadow');
    expect(shadow['sub-back-color'], '#FF101010');
  });

  test('what was set by hand is not lost to a style', () async {
    await settings.write(SettingsService.subtitleTextColor, '#FF8800');
    await settings.write(SettingsService.subtitleBold, true);
    final own = SubtitleLook.read(settings);
    expect(own.adjusted, isTrue);
    expect(SubtitleLook.ownIn(settings), own);

    await SubtitleLook.of(SubtitleStyle.neon).choose(settings);
    await SubtitleLook.of(SubtitleStyle.comic).choose(settings);
    expect(SubtitleLook.read(settings), SubtitleLook.of(SubtitleStyle.comic));
    expect(SubtitleLook.ownIn(settings), own);

    await SubtitleLook.ownIn(settings)!.choose(settings);
    expect(SubtitleLook.read(settings), own);
  });

  test('a look that cannot be read back is as good as none', () async {
    for (final text in ['', 'nonsense', '[]', '{"style":"gone"}', '{"style":"neon"}']) {
      await settings.write(SettingsService.subtitleOwnLook, text);
      expect(SubtitleLook.ownIn(settings), isNull, reason: text);
    }
  });

  test('a colour mpv would refuse becomes the usual one', () async {
    for (final bad in ['red', '#FFF', '4294967295', '']) {
      await settings.write(SettingsService.subtitleTextColor, bad);
      await settings.write(SettingsService.subtitleBorderColor, bad);
      expect(SubtitleLook.read(settings), SubtitleLook.of(SubtitleStyle.classic), reason: bad);
    }
    await settings.write(SettingsService.subtitleTextColor, 'ffee00');
    expect(SubtitleLook.read(settings).textColor, '#FFEE00');
  });

  group('subtitles with a look of their own', () {
    SubAssOverride policy(SubtitleStyle style) => SubtitleLook.of(style).policyIn(settings);
    String typeface(SubtitleStyle style) => SubtitleLook.of(style).typefaceIn(settings, styled: true);

    test('take the style, but stay as they are in the classic one', () {
      expect(policy(SubtitleStyle.classic), settings.read(SettingsService.subAssOverride));
      expect(policy(SubtitleStyle.neon), SubAssOverride.force);
      expect(typeface(SubtitleStyle.neon), 'lgscobra neon');
    });

    test('keep their look when the viewer wants that, down to a missing typeface', () async {
      await settings.write(SettingsService.subtitleStyleOnStyled, false);
      expect(policy(SubtitleStyle.neon), settings.read(SettingsService.subAssOverride));
      expect(typeface(SubtitleStyle.neon), SubtitleFontLoader.fontName);
      expect(SubtitleLook.of(SubtitleStyle.neon).typefaceIn(settings, styled: false), 'lgscobra neon');
    });

    test('follow a stronger policy', () async {
      await settings.write(SettingsService.subAssOverride, SubAssOverride.strip);
      expect(policy(SubtitleStyle.neon), SubAssOverride.strip);
      expect(policy(SubtitleStyle.classic), SubAssOverride.strip);
    });
  });
}
