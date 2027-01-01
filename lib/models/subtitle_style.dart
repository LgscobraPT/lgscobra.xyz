/// A style from the gallery of subtitle styles.
///
/// Measures are those of mpv: in parts of a picture 720 high. All but
/// [classic] are written in a typeface of their own, made by
/// `scripts/codegen/make_subtitle_fonts.py`.
enum SubtitleStyle {
  /// What the app always had.
  classic(outline: 3),

  /// Warm white with a soft edge, as printed on film.
  cinema(
    textColor: '#FFF1D6',
    outline: 1,
    outlineColor: '#1A1208',
    blur: 0.6,
    shadow: 2,
    shadowOpacity: 60,
    spacing: 0.3,
  ),

  /// Thick, rounded letters with a navy edge.
  anime(outline: 4, outlineColor: '#13294B', shadow: 1.6, shadowOpacity: 60),

  /// Blurring the outline leaves a light around the letters.
  neon(textColor: '#F2FDFF', outline: 3, outlineColor: '#00B4FF', blur: 4, spacing: 0.6),

  /// The slanted yellow of old prints.
  arthouse(textColor: '#FFE14D', outline: 2),

  /// Light letters that stand out by a soft darkness alone.
  whisper(outline: 3, blur: 6, spacing: 0.2),

  /// Made to be read from afar: Atkinson Hyperlegible on a dark plate.
  clear(boxOpacity: 80, spacing: 0.2),

  /// Dark letters on paper, like a speech bubble.
  comic(textColor: '#15130F', boxColor: '#FFFDF4', boxOpacity: 96),

  typewriter(textColor: '#F1E6CC', outline: 2, outlineColor: '#1F1810', shadow: 1.5, shadowOpacity: 60, spacing: -0.3),

  /// Old gold, for tales of long ago.
  storybook(
    textColor: '#F6DFA4',
    outline: 2,
    outlineColor: '#2A1606',
    blur: 0.7,
    shadow: 1.2,
    shadowOpacity: 65,
    spacing: 0.1,
  ),

  /// Pixels with a hard shadow.
  arcade(outline: 2, outlineColor: '#101010', shadow: 3, shadowColor: '#101010', shadowOpacity: 100, spacing: 0.4),

  /// The loud captions of Japanese television.
  karaoke(outline: 4, outlineColor: '#F0307A', shadow: 1.6, shadowOpacity: 60, spacing: 0.2);

  const SubtitleStyle({
    this.textColor = '#FFFFFF',
    this.outline = 0,
    this.outlineColor = '#000000',
    this.boxColor = '#000000',
    this.boxOpacity = 0,
    this.blur = 0,
    this.shadow = 0,
    this.shadowColor = '#000000',
    this.shadowOpacity = 0,
    this.spacing = 0,
  });

  final String textColor;
  final int outline;
  final String outlineColor;

  /// The plate behind the words, there while [boxOpacity] (percent) is not 0.
  final String boxColor;
  final int boxOpacity;

  /// How soft the edge of the letters is.
  final double blur;

  /// How far the shadow falls to the right and down.
  final double shadow;
  final String shadowColor;
  final int shadowOpacity;

  /// Between one letter and the next.
  final double spacing;
}
