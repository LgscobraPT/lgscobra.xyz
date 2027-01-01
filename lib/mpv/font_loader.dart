import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../utils/app_logger.dart';

/// One bundled subtitle font: its asset, the file name libass sees, and the
/// asset's byte length, which is what decides whether an extracted copy is
/// current. The cache directory outlives app updates, so "the file exists"
/// says nothing about which build wrote it; the length does, at the cost of
/// one stat. Every [SubtitleFontLoader.fonts] length is pinned to the real
/// asset by `test/mpv/font_loader_test.dart`, so regenerating a font without
/// updating its length fails the test instead of shipping the stale copy.
class SubtitleFont {
  const SubtitleFont({
    required this.asset,
    required this.fileName,
    required this.length,
    this.standsInForStyles = false,
  });

  /// The typeface of a subtitle style, made by
  /// `scripts/codegen/make_subtitle_fonts.py`.
  const SubtitleFont.ofStyle(String style, {required this.length})
    : asset = 'assets/subtitle_fonts/$style.ttf',
      fileName = 'style-$style.ttf',
      standsInForStyles = false;

  final String asset;
  final String fileName;
  final int length;

  /// Whether it draws what the typefaces of the styles lack, see [FontAliases].
  final bool standsInForStyles;
}

/// Lets a font go by the names of several families.
///
/// libass only looks for a letter among the fonts of the family it was asked
/// for, and on Android it has nowhere else to go. So that a style with a
/// typeface of its own still shows Japanese, or a note in front of a song, the
/// fonts that cover every script are extracted under the names of those
/// typefaces as well.
///
/// They must lose against the typeface wherever both have the letter. libass
/// settles that by weight, and both are regular ones, so the stand-in is
/// declared a hair lighter: too little to be thickened any differently, and
/// enough to be the worse match whether a line asks for regular or bold.
abstract final class FontAliases {
  static const int _standInWeight = 396;

  static Uint8List _nameTable(List<String> families, String postScriptName) {
    final names = [
      for (final family in families) (1, family),
      (2, 'Regular'),
      (4, '${families.first} Regular'),
      (6, postScriptName),
    ];
    final start = 6 + 12 * names.length;
    final table = ByteData(start + 2 * names.fold(0, (sum, name) => sum + name.$2.length));
    table
      ..setUint16(2, names.length)
      ..setUint16(4, start);
    var at = 0;
    for (final (index, (id, text)) in names.indexed) {
      final record = 6 + 12 * index;
      table
        ..setUint16(record, 3) // Windows, Unicode, American English.
        ..setUint16(record + 2, 1)
        ..setUint16(record + 4, 0x409)
        ..setUint16(record + 6, id)
        ..setUint16(record + 8, 2 * text.length)
        ..setUint16(record + 10, at);
      for (final unit in text.codeUnits) {
        table.setUint16(start + at, unit);
        at += 2;
      }
    }
    return table.buffer.asUint8List();
  }

  static int _aligned(int length) => (length + 3) & ~3;

  /// How long [add] makes a font of [length] bytes.
  static int lengthWith(int length, List<String> families, String postScriptName) =>
      _aligned(length) + _nameTable(families, postScriptName).length;

  /// A copy of [font] that goes by all [families].
  static Uint8List add(ByteData font, List<String> families, String postScriptName) {
    final names = _nameTable(families, postScriptName);
    final start = _aligned(font.lengthInBytes);
    final copy = Uint8List(start + names.length)
      ..setAll(0, font.buffer.asUint8List(font.offsetInBytes, font.lengthInBytes))
      ..setAll(start, names);
    final bytes = ByteData.sublistView(copy);
    for (var record = 12; record < 12 + 16 * font.getUint16(4); record += 16) {
      switch (String.fromCharCodes(copy, record, record + 4)) {
        case 'name':
          bytes
            ..setUint32(record + 8, start)
            ..setUint32(record + 12, names.length);
        case 'OS/2':
          bytes.setUint16(bytes.getUint32(record + 8) + 4, _standInWeight);
      }
    }
    return copy;
  }
}

/// Extracts font files from Flutter assets to the cache directory for
/// comprehensive Unicode coverage (including CJK and Hangul characters) for
/// libass subtitles.
///
/// GoNotoCurrent (the primary font) covers every common script except Korean,
/// and the Android libmpv build has no fontconfig/system-font fallback, so
/// libass can only find glyphs in this directory. libass only considers fonts
/// whose name-table family equals the requested `sub-font` ([fontName]) and
/// then picks, per codepoint, the candidate that has the glyph. The Hangul
/// companion next to the primary therefore carries the primary's family name
/// (not its upstream one) and exactly the codepoints the primary lacks: the
/// 11172 Hangul syllables. It is generated from GoNotoKurrent-Regular
/// (satbyy/go-noto-universal v7.0) by
/// `scripts/codegen/generate_hangul_subtitle_font.py`, which also verifies
/// those invariants (`--check`).
class SubtitleFontLoader {
  static const String _fontName = 'Go Noto Current-Regular';

  /// Font files extracted to the subtitle fonts directory, in extraction order:
  /// the primary, then its Hangul-syllable companion (see class docs).
  static const List<SubtitleFont> fonts = [
    SubtitleFont(
      asset: 'assets/go-noto-current-regular.ttf',
      fileName: 'go-noto-current-regular.ttf',
      length: 14700060,
      standsInForStyles: true,
    ),
    SubtitleFont(
      asset: 'assets/go-noto-kurrent-hangul.ttf',
      fileName: 'go-noto-kurrent-hangul.ttf',
      length: 1976696,
      standsInForStyles: true,
    ),
    ...styleFonts,
  ];

  /// One for each subtitle style that has a typeface of its own.
  static const List<SubtitleFont> styleFonts = [
    SubtitleFont.ofStyle('cinema', length: 48436),
    SubtitleFont.ofStyle('anime', length: 282960),
    SubtitleFont.ofStyle('neon', length: 62380),
    SubtitleFont.ofStyle('arthouse', length: 100560),
    SubtitleFont.ofStyle('whisper', length: 30760),
    SubtitleFont.ofStyle('clear', length: 42212),
    SubtitleFont.ofStyle('comic', length: 55572),
    SubtitleFont.ofStyle('typewriter', length: 38328),
    SubtitleFont.ofStyle('storybook', length: 123888),
    SubtitleFont.ofStyle('arcade', length: 35900),
    SubtitleFont.ofStyle('karaoke', length: 90728),
  ];

  /// The family of the typeface made for [style].
  static String familyOf(String style) => 'lgscobra $style';

  static final List<String> _families = [
    _fontName,
    for (final font in styleFonts) familyOf(path.basenameWithoutExtension(font.asset)),
  ];

  /// The length of [font] once it is extracted.
  @visibleForTesting
  static int extractedLength(SubtitleFont font) => font.standsInForStyles
      ? FontAliases.lengthWith(font.length, _families, path.basenameWithoutExtension(font.fileName))
      : font.length;

  /// Suffix of a copy still being written; a leftover one is stale by definition.
  static const String _partialSuffix = '.partial';

  /// In-memory cache of the resolved font directory. The filesystem work
  /// (temp dir lookup, length checks, asset extraction) is idempotent per
  /// process — caching the result skips ~20ms on every subsequent Player
  /// instantiation.
  static Future<String?>? _cachedFontDir;

  static Future<String?> loadSubtitleFont() {
    return _cachedFontDir ??= _loadSubtitleFontOnce();
  }

  /// Forget the resolved directory so the next [loadSubtitleFont] re-runs the
  /// extraction against the current temp directory.
  @visibleForTesting
  static void resetForTesting() {
    _cachedFontDir = null;
  }

  static Future<String?> _loadSubtitleFontOnce() async {
    try {
      final cacheDir = await getTemporaryDirectory();
      final fontDir = Directory(path.join(cacheDir.path, 'subtitle_fonts'));
      await fontDir.create(recursive: true);

      // libass loads every file in the directory, so anything that is not a
      // current copy of a bundled font has to go: an earlier build's version
      // of the same file name, a copy truncated by a crash, an interrupted
      // write. Length is the currency check; a file of the right name and
      // length is a copy of the asset this build ships.
      final expected = {for (final font in fonts) font.fileName: extractedLength(font)};
      final current = <String>{};
      await for (final entry in fontDir.list(followLinks: false)) {
        final name = path.basename(entry.path);
        if (entry is File && expected[name] == await entry.length()) {
          current.add(name);
        } else {
          await entry.delete(recursive: true);
        }
      }

      for (final font in fonts) {
        if (current.contains(font.fileName)) continue;
        final data = await rootBundle.load(font.asset);
        final partial = File(path.join(fontDir.path, font.fileName + _partialSuffix));
        final bytes = font.standsInForStyles
            ? FontAliases.add(data, _families, path.basenameWithoutExtension(font.fileName))
            : data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
        await partial.writeAsBytes(bytes, flush: true);
        await partial.rename(path.join(fontDir.path, font.fileName));
      }

      return fontDir.path;
    } catch (e, st) {
      appLogger.w('Failed to load subtitle font', error: e, stackTrace: st);
      return null;
    }
  }

  static String get fontName => _fontName;

  /// Where the typeface made for [style] is, for a player that reads the file
  /// by itself.
  static Future<String?> pathOf(String style) async {
    final directory = await loadSubtitleFont();
    if (directory == null) return null;
    return path.join(directory, SubtitleFont.ofStyle(style, length: 0).fileName);
  }
}
