import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../i18n/strings.g.dart';
import '../media/ids.dart';
import '../media/media_item.dart';
import '../models/subtitle_style.dart';
import '../services/settings_service.dart';
import '../services/subtitle_look.dart';
import '../theme/aurora.dart';
import '../theme/mono_tokens.dart';
import '../utils/media_image_helper.dart';
import '../utils/provider_extensions.dart';
import 'app_icon.dart';
import 'growing_card.dart';
import 'optimized_media_image.dart';
import 'settings_builder.dart';
import 'subtitle_sample.dart';

/// Everything a [SubtitleLook] and its size and place are read from.
const List<Pref<Object?>> subtitleLookPrefs = [
  SettingsService.subtitleStyle,
  SettingsService.subtitleOwnLook,
  SettingsService.subtitleTextColor,
  SettingsService.subtitleBorderSize,
  SettingsService.subtitleBorderColor,
  SettingsService.subtitleBackgroundColor,
  SettingsService.subtitleBackgroundOpacity,
  SettingsService.subtitleBold,
  SettingsService.subtitleItalic,
];

extension SubtitleStyleWords on SubtitleStyle {
  String get label => switch (this) {
    SubtitleStyle.classic => t.subtitleStyles.names.classic,
    SubtitleStyle.cinema => t.subtitleStyles.names.cinema,
    SubtitleStyle.anime => t.subtitleStyles.names.anime,
    SubtitleStyle.neon => t.subtitleStyles.names.neon,
    SubtitleStyle.arthouse => t.subtitleStyles.names.arthouse,
    SubtitleStyle.whisper => t.subtitleStyles.names.whisper,
    SubtitleStyle.clear => t.subtitleStyles.names.clear,
    SubtitleStyle.comic => t.subtitleStyles.names.comic,
    SubtitleStyle.typewriter => t.subtitleStyles.names.typewriter,
    SubtitleStyle.storybook => t.subtitleStyles.names.storybook,
    SubtitleStyle.arcade => t.subtitleStyles.names.arcade,
    SubtitleStyle.karaoke => t.subtitleStyles.names.karaoke,
  };

  /// Something the style might say.
  String get sample => switch (this) {
    SubtitleStyle.classic => t.subtitleStyles.samples.classic,
    SubtitleStyle.cinema => t.subtitleStyles.samples.cinema,
    SubtitleStyle.anime => t.subtitleStyles.samples.anime,
    SubtitleStyle.neon => t.subtitleStyles.samples.neon,
    SubtitleStyle.arthouse => t.subtitleStyles.samples.arthouse,
    SubtitleStyle.whisper => t.subtitleStyles.samples.whisper,
    SubtitleStyle.clear => t.subtitleStyles.samples.clear,
    SubtitleStyle.comic => t.subtitleStyles.samples.comic,
    SubtitleStyle.typewriter => t.subtitleStyles.samples.typewriter,
    SubtitleStyle.storybook => t.subtitleStyles.samples.storybook,
    SubtitleStyle.arcade => t.subtitleStyles.samples.arcade,
    SubtitleStyle.karaoke => t.subtitleStyles.samples.karaoke,
  };
}

/// What [look] is called: the name of its style, unless the viewer changed it.
String subtitleLookLabel(SubtitleLook look) => look.adjusted ? t.subtitleStyles.own : look.style.label;

/// The looks to choose from, in order: the viewer's own first, if there is one.
List<SubtitleLook> subtitleGallery(SettingsService settings) => [
  ?SubtitleLook.ownIn(settings),
  for (final style in SubtitleStyle.values) SubtitleLook.of(style),
];

/// A still of [item] to lay subtitles over, or a dusk where there is none.
class SubtitleScene extends StatelessWidget {
  const SubtitleScene({super.key, required this.item, required this.width, required this.height});

  final MediaItem? item;
  final double width;
  final double height;

  static const Widget _dusk = DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF223047), Color(0xFF5B6B80), Color(0xFF1B2029), Color(0xFF0B0D11)],
        stops: [0, 0.5, 0.62, 1],
      ),
    ),
    child: SizedBox.expand(),
  );

  @override
  Widget build(BuildContext context) {
    final item = this.item;
    final picture = item?.artPath;
    if (item == null || picture == null) return _dusk;
    return OptimizedMediaImage(
      client: context.tryGetMediaClientForServer(serverIdOrNull(item.serverId)),
      imagePath: picture,
      width: width,
      height: height,
      imageType: ImageType.art,
      placeholder: (_, _) => _dusk,
      errorWidget: (_, _, _) => _dusk,
    );
  }
}

/// A look of the gallery: a scene with a few words in it, and its name.
class SubtitleLookTile extends StatelessWidget {
  const SubtitleLookTile({
    super.key,
    required this.look,
    required this.width,
    required this.scene,
    required this.onTap,
    this.onLit,
    this.focusNode,
  });

  final SubtitleLook look;
  final double width;

  /// The title the scene is from.
  final MediaItem? scene;
  final VoidCallback onTap;
  final ValueChanged<bool>? onLit;
  final FocusNode? focusNode;

  static const double _radius = 16;
  static double heightFor(double width) => width * 9 / 16 + 32;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final height = width * 9 / 16;
    final label = subtitleLookLabel(look);
    return SettingsBuilder(
      prefs: subtitleLookPrefs,
      builder: (context) {
        final chosen = SubtitleLook.read(SettingsService.instance) == look;
        return CardPressable(
          label: label,
          checked: chosen,
          radius: _radius,
          focusNode: focusNode,
          onTap: onTap,
          onLit: onLit,
          builder: (context, lit) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: tk.fast,
                height: height,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(_radius), color: Colors.black),
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(_radius),
                  border: Border.all(
                    width: chosen ? 2 : 1,
                    color: chosen ? tk.auroraMark : tk.text.withValues(alpha: lit ? 0.4 : 0.1),
                  ),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    AnimatedScale(
                      scale: lit ? 1.08 : 1,
                      duration: tk.expressive,
                      curve: Curves.easeOutCubic,
                      child: SubtitleScene(item: scene, width: width, height: height),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(8, 8, 8, height * 0.14),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.bottomCenter,
                        // Larger than in a film, to be told apart.
                        child: SubtitleSample(look.style.sample, look: look, unit: width / 330, maxLines: 1),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 32,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (chosen) ...[
                      AppIcon(Symbols.check_rounded, size: 16, color: tk.accent),
                      const SizedBox(width: 4),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: chosen || lit ? tk.text : tk.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
