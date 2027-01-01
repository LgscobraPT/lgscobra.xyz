import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plezy/models/subtitle_style.dart';
import 'package:plezy/mpv/font_loader.dart';
import 'package:plezy/services/subtitle_look.dart';

import '../test_helpers/io_fakes.dart';

/// Guards the subtitle-font extraction contract: libass on Android MPV has no
/// fontconfig/system fallback, so every script must ship inside the one
/// directory this loader produces. Losing a font here silently regresses
/// glyph coverage for subtitles (e.g. #1932, Korean Hangul).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempRoot;
  late PathProviderPlatform originalPlatform;

  setUp(() {
    originalPlatform = PathProviderPlatform.instance;
    tempRoot = Directory.systemTemp.createTempSync('font_loader_test');
    PathProviderPlatform.instance = FakePathProvider(tempRoot);
    SubtitleFontLoader.resetForTesting();
  });

  tearDown(() {
    SubtitleFontLoader.resetForTesting();
    PathProviderPlatform.instance = originalPlatform;
    tempRoot.deleteSync(recursive: true);
  });

  test('extracts every font into one directory', () async {
    final fontDir = await SubtitleFontLoader.loadSubtitleFont();
    expect(fontDir, isNotNull);
    expect(Directory(fontDir!).existsSync(), isTrue);

    for (final font in SubtitleFontLoader.fonts) {
      final fontFile = File(p.join(fontDir, font.fileName));
      expect(fontFile.existsSync(), isTrue, reason: '${font.fileName} missing');
      final bytes = fontFile.readAsBytesSync();
      expect(bytes.length, SubtitleFontLoader.extractedLength(font), reason: '${font.fileName} is not a full copy');
      // TrueType magic: 0x00010000. Catches a corrupt/truncated asset.
      expect(bytes.sublist(0, 4), Uint8List.fromList([0x00, 0x01, 0x00, 0x00]));
    }
  });

  test('the pinned lengths are the bundled assets', () async {
    // The extracted copy is judged current by length alone, so a regenerated
    // asset whose pin was not updated would never replace the old copy on an
    // existing install.
    for (final font in SubtitleFontLoader.fonts) {
      final asset = await rootBundle.load(font.asset);
      expect(asset.lengthInBytes, font.length, reason: '${font.asset} length pin is stale');
    }
  });

  test('replaces a copy from an earlier build and drops files that are not bundled fonts', () async {
    // The cache directory survives app updates. A font regenerated under the
    // same file name (the Hangul companion was) must still reach an install
    // that extracted the old one, and libass loads every file it finds there.
    final tempDir = await PathProviderPlatform.instance.getTemporaryPath();
    final fontDir = Directory(p.join(tempDir!, 'subtitle_fonts'))..createSync(recursive: true);
    final companion = SubtitleFontLoader.fonts.singleWhere((font) => font.fileName == 'go-noto-kurrent-hangul.ttf');
    final stale = File(p.join(fontDir.path, companion.fileName))..writeAsBytesSync(List.filled(4096, 0xAB));
    final leftover = File(p.join(fontDir.path, 'go-noto-old-companion.ttf'))..writeAsBytesSync([1, 2, 3]);
    final partial = File(p.join(fontDir.path, '${companion.fileName}.partial'))..writeAsBytesSync([4, 5, 6]);

    final resolved = await SubtitleFontLoader.loadSubtitleFont();

    expect(resolved, fontDir.path);
    expect(stale.lengthSync(), SubtitleFontLoader.extractedLength(companion), reason: 'stale companion was kept');
    expect(leftover.existsSync(), isFalse, reason: 'unrelated file survived');
    expect(partial.existsSync(), isFalse, reason: 'interrupted write survived');
    expect(fontDir.listSync().map((e) => p.basename(e.path)).toSet(), {
      for (final font in SubtitleFontLoader.fonts) font.fileName,
    });
  });

  test('default font name stays Go Noto Current-Regular', () {
    // configureSubtitleFonts() sets sub-font to this exact name.
    expect(SubtitleFontLoader.fontName, 'Go Noto Current-Regular');
  });

  test('the fonts that cover every script go by the name of every typeface', () async {
    // libass only scores fonts whose Microsoft-platform family (name ID 1)
    // equals sub-font, then picks per codepoint the one that has the glyph.
    // A companion under its upstream family is never a candidate, so Korean
    // would render from the primary's jamo instead of its syllables, and a
    // style without Japanese letters of its own would show boxes.
    final fontDir = await SubtitleFontLoader.loadSubtitleFont();
    expect(fontDir, isNotNull);
    final styles = [for (final font in SubtitleFontLoader.styleFonts) p.basenameWithoutExtension(font.asset)];
    for (final font in SubtitleFontLoader.fonts) {
      final families = _microsoftFamilyNames(File(p.join(fontDir!, font.fileName)).readAsBytesSync());
      expect(
        families,
        font.standsInForStyles
            ? [SubtitleFontLoader.fontName, for (final style in styles) SubtitleFontLoader.familyOf(style)]
            : [SubtitleFontLoader.familyOf(p.basenameWithoutExtension(font.asset))],
        reason: font.fileName,
      );
    }
    expect(SubtitleFontLoader.fonts.where((font) => font.standsInForStyles), hasLength(2));
  });

  test('a typeface wins against the fonts that stand in for it', () async {
    // Both are regular ones, and libass takes the closest weight first. A
    // stand-in of the same weight would take letters away from the style.
    final fontDir = await SubtitleFontLoader.loadSubtitleFont();
    int weightOf(SubtitleFont font) {
      final bytes = File(p.join(fontDir!, font.fileName)).readAsBytesSync();
      return ByteData.sublistView(bytes).getUint16(_tableStart(bytes, 'OS/2')! + 4);
    }

    for (final font in SubtitleFontLoader.fonts) {
      expect(weightOf(font), font.standsInForStyles ? inInclusiveRange(390, 399) : 400, reason: font.fileName);
    }
  });

  test('every style with a typeface of its own ships it', () async {
    expect(
      {
        for (final font in SubtitleFontLoader.styleFonts)
          SubtitleFontLoader.familyOf(p.basenameWithoutExtension(font.asset)),
      },
      {
        for (final style in SubtitleStyle.values)
          if (style != SubtitleStyle.classic) SubtitleLook.familyOf(style),
      },
    );
    final path = await SubtitleFontLoader.pathOf('neon');
    expect(File(path!).existsSync(), isTrue);
  });
}

/// Where the table called [tag] starts in an sfnt.
int? _tableStart(Uint8List bytes, String tag) {
  final data = ByteData.sublistView(bytes);
  for (var record = 12; record < 12 + 16 * data.getUint16(4); record += 16) {
    if (String.fromCharCodes(bytes, record, record + 4) == tag) return data.getUint32(record + 8);
  }
  return null;
}

/// Name-ID-1 (family) strings of an sfnt's Microsoft-platform records, the
/// records libass reads; they are UTF-16BE by spec.
List<String> _microsoftFamilyNames(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  const platformMicrosoft = 3;
  const nameIdFamily = 1;

  final nameTable = _tableStart(bytes, 'name');
  if (nameTable == null) return const [];

  final count = data.getUint16(nameTable + 2);
  final storage = nameTable + data.getUint16(nameTable + 4);
  final families = <String>[];
  for (var i = 0; i < count; i++) {
    final record = nameTable + 6 + i * 12;
    if (data.getUint16(record) != platformMicrosoft || data.getUint16(record + 6) != nameIdFamily) continue;
    final length = data.getUint16(record + 8);
    final offset = storage + data.getUint16(record + 10);
    families.add(String.fromCharCodes([for (var j = 0; j < length; j += 2) data.getUint16(offset + j)]));
  }
  return families;
}
