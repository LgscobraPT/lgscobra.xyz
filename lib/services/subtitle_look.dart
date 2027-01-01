import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/subtitle_style.dart';
import '../mpv/font_loader.dart';
import '../utils/app_logger.dart';
import 'settings_service.dart';

/// How subtitles are drawn: a [SubtitleStyle], and what the viewer may have
/// changed about it by hand.
///
/// How large they are and where they stand is not part of it, so that stays
/// put from one style to the next.
@immutable
class SubtitleLook {
  const SubtitleLook({
    required this.style,
    required this.textColor,
    required this.outline,
    required this.outlineColor,
    required this.boxColor,
    required this.boxOpacity,
    this.bold = false,
    this.italic = false,
  });

  /// [style] as it is in the gallery.
  SubtitleLook.of(this.style)
    : textColor = style.textColor,
      outline = style.outline,
      outlineColor = style.outlineColor,
      boxColor = style.boxColor,
      boxOpacity = style.boxOpacity,
      bold = false,
      italic = false;

  /// What is set at the moment.
  factory SubtitleLook.read(SettingsService settings) => SubtitleLook(
    style: settings.read(SettingsService.subtitleStyle),
    textColor: _color(settings.read(SettingsService.subtitleTextColor), SettingsService.subtitleTextColor),
    outline: settings.read(SettingsService.subtitleBorderSize),
    outlineColor: _color(settings.read(SettingsService.subtitleBorderColor), SettingsService.subtitleBorderColor),
    boxColor: _color(settings.read(SettingsService.subtitleBackgroundColor), SettingsService.subtitleBackgroundColor),
    boxOpacity: settings.read(SettingsService.subtitleBackgroundOpacity),
    bold: settings.read(SettingsService.subtitleBold),
    italic: settings.read(SettingsService.subtitleItalic),
  );

  static SubtitleLook? _fromJson(String? text) {
    if (text == null) return null;
    try {
      final json = jsonDecode(text) as Map<String, dynamic>;
      return SubtitleLook(
        style: SubtitleStyle.values.byName(json['style'] as String),
        textColor: _color(json['text'] as String, SettingsService.subtitleTextColor),
        outline: (json['outline'] as int).clamp(0, 5),
        outlineColor: _color(json['outlineColor'] as String, SettingsService.subtitleBorderColor),
        boxColor: _color(json['box'] as String, SettingsService.subtitleBackgroundColor),
        boxOpacity: (json['boxOpacity'] as int).clamp(0, 100),
        bold: json['bold'] as bool,
        italic: json['italic'] as bool,
      );
    } catch (error) {
      appLogger.w('The own subtitle look could not be read', error: error);
      return null;
    }
  }

  String _toJson() => jsonEncode({
    'style': style.name,
    'text': textColor,
    'outline': outline,
    'outlineColor': outlineColor,
    'box': boxColor,
    'boxOpacity': boxOpacity,
    'bold': bold,
    'italic': italic,
  });

  /// mpv's OPT_COLOR parser accepts only #RRGGBB / #AARRGGBB (plus r/g/b/a
  /// floats). The stored subtitle colours are free-form strings, so a legacy,
  /// tampered or foreign value (named colour, 3-digit hex, ARGB-int text) makes
  /// mpv refuse the write with MPV_ERROR_PROPERTY_FORMAT. Sanitized here so a
  /// bad preference degrades to the default colour instead of failing playback.
  static String _color(String value, Pref<String> pref) {
    final cleaned = value.replaceFirst('#', '').toUpperCase();
    return RegExp(r'^[0-9A-F]{6}([0-9A-F]{2})?$').hasMatch(cleaned) ? '#$cleaned' : pref.resolvedDefault;
  }

  final SubtitleStyle style;
  final String textColor;
  final int outline;
  final String outlineColor;
  final String boxColor;
  final int boxOpacity;
  final bool bold;
  final bool italic;

  bool get hasBox => boxOpacity > 0;

  /// Between the words and the edge of the plate behind them.
  static const double boxPadding = 7;

  /// Whether the viewer changed something about [style].
  bool get adjusted => this != SubtitleLook.of(style);

  /// The look the viewer made, which choosing a style does not lose.
  static SubtitleLook? ownIn(SettingsService settings) {
    final now = SubtitleLook.read(settings);
    return now.adjusted ? now : _fromJson(settings.read(SettingsService.subtitleOwnLook));
  }

  /// The family of the typeface, as libass and the app know it.
  String get fontFamily => familyOf(style);
  static String familyOf(SubtitleStyle style) =>
      style == SubtitleStyle.classic ? SubtitleFontLoader.fontName : SubtitleFontLoader.familyOf(style.name);

  /// Makes this the look from now on.
  Future<void> choose(SettingsService settings) async {
    final before = SubtitleLook.read(settings);
    if (before.adjusted && before != this) await settings.write(SettingsService.subtitleOwnLook, before._toJson());
    await settings.write(SettingsService.subtitleStyle, style);
    await settings.write(SettingsService.subtitleTextColor, textColor);
    await settings.write(SettingsService.subtitleBorderSize, outline);
    await settings.write(SettingsService.subtitleBorderColor, outlineColor);
    await settings.write(SettingsService.subtitleBackgroundColor, boxColor);
    await settings.write(SettingsService.subtitleBackgroundOpacity, boxOpacity);
    await settings.write(SettingsService.subtitleBold, bold);
    await settings.write(SettingsService.subtitleItalic, italic);
  }

  /// What may be done to subtitles that bring a look of their own (ASS).
  ///
  /// They are redrawn in the style, except for signs and songs that stand in a
  /// place of their own, unless the viewer wants them as they came or has set
  /// something stronger.
  SubAssOverride policyIn(SettingsService settings) {
    final policy = settings.read(SettingsService.subAssOverride);
    final open = policy == SubAssOverride.no || policy == SubAssOverride.yes || policy == SubAssOverride.scale;
    return open && style != SubtitleStyle.classic && settings.read(SettingsService.subtitleStyleOnStyled)
        ? SubAssOverride.force
        : policy;
  }

  /// The typeface to ask for while the film shows subtitles that are [styled],
  /// which bring a look of their own, or plain ones.
  ///
  /// Styled ones that stay as they came only need it where a typeface of theirs
  /// is missing, and the one of a style would give that away.
  String typefaceIn(SettingsService settings, {required bool styled}) {
    final policy = policyIn(settings);
    final redrawn = policy == SubAssOverride.force || policy == SubAssOverride.strip;
    return styled && !redrawn ? familyOf(SubtitleStyle.classic) : fontFamily;
  }

  /// This look in the words of mpv, all but the policy for styled subtitles,
  /// and with the typeface for plain ones.
  ///
  /// Every property is named each time, so that nothing of the style before is
  /// left over.
  List<(String, String)> get properties {
    String withOpacity(String color, int percent) {
      final alpha = (percent * 255 / 100).toInt().toRadixString(16).padLeft(2, '0').toUpperCase();
      return '#$alpha${color.replaceFirst('#', '')}';
    }

    return [
      ('sub-font', fontFamily),
      ('sub-color', textColor),
      ('sub-border-size', '$outline'),
      ('sub-border-color', outlineColor),
      ('sub-bold', bold ? 'yes' : 'no'),
      ('sub-italic', italic ? 'yes' : 'no'),
      ('sub-spacing', '${style.spacing}'),
      ('sub-blur', '${style.blur}'),
      // One colour and one measure serve the plate and the shadow alike.
      (
        'sub-back-color',
        hasBox ? withOpacity(boxColor, boxOpacity) : withOpacity(style.shadowColor, style.shadowOpacity),
      ),
      ('sub-shadow-offset', '${hasBox ? boxPadding : style.shadow}'),
      ('sub-border-style', hasBox ? 'background-box' : 'outline-and-shadow'),
    ];
  }

  @override
  bool operator ==(Object other) =>
      other is SubtitleLook &&
      other.style == style &&
      other.textColor == textColor &&
      other.outline == outline &&
      other.outlineColor == outlineColor &&
      other.boxColor == boxColor &&
      other.boxOpacity == boxOpacity &&
      other.bold == bold &&
      other.italic == italic;

  @override
  int get hashCode => Object.hash(style, textColor, outline, outlineColor, boxColor, boxOpacity, bold, italic);
}
