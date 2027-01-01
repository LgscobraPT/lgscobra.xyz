import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/look/picture_tones.dart';
import 'package:plezy/look/title_look.dart';
import 'package:plezy/look/title_mood.dart';
import 'package:plezy/theme/mono_theme.dart';

const _bases = {
  'light': MonoPalette.light,
  'dark': MonoPalette.dark,
  'oled': MonoPalette.oled,
  'cobra': MonoPalette.cobra,
  'ember': MonoPalette.ember,
  'glacier': MonoPalette.glacier,
  'forest': MonoPalette.forest,
  'plum': MonoPalette.plum,
  'paper': MonoPalette.paper,
};

double _contrast(Color over, Color under) => MonoPalette.contrastRatio(Color.alphaBlend(over, under), under);

void main() {
  test('everything can be read, whatever the film and the theme', () {
    for (final MapEntry(key: name, value: base) in _bases.entries) {
      for (final mood in TitleMood.values) {
        for (var hue = 0.0; hue < 360; hue += 15) {
          for (final (light, chroma) in const [(0.15, 0.05), (0.5, 0.02), (0.9, 0.2), (0.6, 0.3)]) {
            final tone = Tone(light, chroma, hue);
            final palette = TitleLook(
              tones: PictureTones(
                ground: tone,
                accent: tone,
                second: tone.copyWith(hue: (hue + 150) % 360),
              ),
              mood: mood,
            ).paletteOver(base);
            final what = '$name, ${mood.name}, $hue, $light';
            expect(palette.brightness, base.brightness, reason: what);
            for (final under in [palette.bg, palette.surface]) {
              expect(_contrast(palette.text, under), greaterThan(7), reason: what);
              expect(_contrast(palette.textMuted, under), greaterThan(4.5), reason: what);
              expect(_contrast(palette.accent, under), greaterThan(3), reason: what);
            }
            expect(_contrast(palette.onFill!, palette.fill!), greaterThan(4.5), reason: what);
          }
        }
      }
    }
  });

  TitleLook look(Tone ground, Tone accent, [Tone? second]) => TitleLook(
    tones: PictureTones(ground: ground, accent: accent, second: second ?? accent),
    mood: TitleMood.space,
  );

  test('a black page stays black at heart', () {
    final bright = look(const Tone(0.9, 0.3, 80), const Tone(0.9, 0.3, 80));
    expect(bright.paletteOver(MonoPalette.cobra).bg.computeLuminance(), lessThan(0.02));
    // A screen that turns its pixels off keeps them off.
    expect(bright.paletteOver(MonoPalette.oled).bg, MonoPalette.oled.bg);
  });

  test('a cold film with something warm in it has a cold night and a warm mark', () {
    const cold = Tone(0.4, 0.1, 220), warm = Tone(0.7, 0.15, 60);
    for (final (accent, second) in [(cold, warm), (warm, cold)]) {
      final palette = look(accent, accent, second).paletteOver(MonoPalette.cobra);
      expect(Tone.between(Tone.fromRgb24(palette.fill!.toARGB32()).hue, 60), lessThan(8));
      expect(Tone.between(Tone.fromRgb24(palette.bg.toARGB32()).hue, 220), lessThan(25));
    }
  });

  test('two titles have two looks', () {
    final arcane = look(const Tone(0.3, 0.08, 260), const Tone(0.6, 0.17, 15));
    final dune = look(const Tone(0.5, 0.06, 180), const Tone(0.7, 0.12, 80));
    expect(arcane.paletteOver(MonoPalette.cobra).fill, isNot(dune.paletteOver(MonoPalette.cobra).fill));
    expect(arcane.paletteOver(MonoPalette.cobra).bg, isNot(dune.paletteOver(MonoPalette.cobra).bg));
  });

  test('headings take the lettering, and the rest of the text does not', () {
    final base = monoTheme(MonoPalette.cobra);
    final theme = TitleLook(
      tones: const PictureTones(ground: Tone(0.3, 0.08, 260), accent: Tone(0.6, 0.17, 15), second: Tone(0.6, 0.17, 15)),
      mood: TitleMood.fire,
      lettering: TitleMood.anime,
    ).themeOver(base);
    expect(theme.textTheme.displaySmall!.fontFamily, 'Look Anime');
    expect(theme.textTheme.titleLarge!.fontFamily, 'Look Anime');
    expect(theme.textTheme.bodyMedium!.fontFamily, base.textTheme.bodyMedium!.fontFamily);
    expect(theme.textTheme.titleMedium!.fontFamily, base.textTheme.titleMedium!.fontFamily);
  });
}
