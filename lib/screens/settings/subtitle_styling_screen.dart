import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../providers/discover_provider.dart';
import '../../services/settings_service.dart';
import '../../services/subtitle_look.dart';
import '../../theme/mono_tokens.dart';
import '../../widgets/setting_tile.dart';
import '../../widgets/settings_builder.dart';
import '../../widgets/settings_page.dart';
import '../../widgets/settings_section.dart';
import '../../widgets/subtitle_sample.dart';
import '../../widgets/subtitle_style_gallery.dart';
import 'settings_utils.dart';

/// How subtitles look: a scene that shows it, the gallery of styles, and below
/// it everything that can be set by hand.
class SubtitleStylingScreen extends StatefulWidget {
  const SubtitleStylingScreen({super.key});

  @override
  State<SubtitleStylingScreen> createState() => _SubtitleStylingScreenState();
}

class _SubtitleStylingScreenState extends State<SubtitleStylingScreen> {
  static const double _side = 16;
  static const double _gap = 12;

  /// The look that is pointed at, or null for the chosen one.
  final _tried = ValueNotifier<SubtitleLook?>(null);
  late final MediaItem? _scene = _findScene();

  @override
  void dispose() {
    _tried.dispose();
    super.dispose();
  }

  /// Something they are watching, or else anything from Home with a picture.
  MediaItem? _findScene() {
    final home = context.read<DiscoverProvider?>();
    if (home == null) return null;
    return home.onDeck
        .followedBy(home.hubs.expand((hub) => hub.items))
        .where((item) => item.artPath != null)
        .firstOrNull;
  }

  void _try(SubtitleLook look, bool lit) {
    if (lit) {
      _tried.value = look;
    } else if (_tried.value == look) {
      _tried.value = null;
    }
  }

  Widget _gallery() => SettingsBuilder(
    prefs: subtitleLookPrefs,
    builder: (context) {
      final looks = subtitleGallery(SettingsService.instance);
      return SliverLayoutBuilder(
        builder: (context, constraints) {
          final room = constraints.crossAxisExtent - 2 * _side;
          final columns = math.max(2, (room / 250).round());
          final width = (room - (columns - 1) * _gap) / columns;
          return SliverPadding(
            padding: const EdgeInsets.fromLTRB(_side, _gap, _side, 0),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: _gap,
                mainAxisSpacing: 4,
                mainAxisExtent: SubtitleLookTile.heightFor(width),
              ),
              itemCount: looks.length,
              itemBuilder: (context, index) {
                final look = looks[index];
                return SubtitleLookTile(
                  key: ValueKey(look),
                  look: look,
                  width: width,
                  scene: _scene,
                  onLit: (lit) => _try(look, lit),
                  onTap: () => unawaited(look.choose(SettingsService.instance)),
                );
              },
            ),
          );
        },
      );
    },
  );

  String _assOverrideLabel(SubAssOverride value) {
    return switch (value) {
      SubAssOverride.no => t.common.no,
      SubAssOverride.yes => t.common.yes,
      SubAssOverride.scale => t.subtitlingStyling.overrideScale,
      SubAssOverride.force => t.subtitlingStyling.overrideForce,
      SubAssOverride.strip => t.subtitlingStyling.overrideStrip,
    };
  }

  String _formatPosition(int value) {
    if (value == 0) return t.subtitlingStyling.positionTop;
    if (value == 100) return t.subtitlingStyling.positionBottom;
    return '$value%';
  }

  String _renderResolutionLabel(SubtitleRenderResolution value) {
    return switch (value) {
      SubtitleRenderResolution.screen => t.subtitlingStyling.renderResolutionScreen,
      SubtitleRenderResolution.video => t.subtitlingStyling.renderResolutionVideo,
      SubtitleRenderResolution.threeQuarter => '¾',
      SubtitleRenderResolution.half => '½',
      SubtitleRenderResolution.third => '⅓',
      SubtitleRenderResolution.quarter => '¼',
    };
  }

  @override
  Widget build(BuildContext context) {
    // Each backend exposes its own text-subtitle placement preference.
    final exoActive = Platform.isAndroid && SettingsService.instance.read(SettingsService.useExoPlayer);
    final screen = MediaQuery.sizeOf(context);
    return SettingsPage.slivers(
      title: Text(t.screens.subtitleStyling),
      slivers: [
        SliverPersistentHeader(
          pinned: true,
          delegate: _StageDelegate(
            height: math.max(150, math.min(screen.width * 9 / 16, screen.height * 0.36)),
            scene: _scene,
            tried: _tried,
          ),
        ),
        _gallery(),
        SliverList.list(children: _byHand(exoActive)),
      ],
    );
  }

  List<Widget> _byHand(bool exoActive) => [
    SettingsGroup(
      title: t.subtitlingStyling.text,
      children: [
        SettingSwitchTile(
          pref: SettingsService.subtitleStyleOnStyled,
          icon: Symbols.style_rounded,
          title: t.subtitleStyles.onStyled,
          subtitle: t.subtitleStyles.onStyledDescription,
        ),
        SettingSelectionTile<SubAssOverride>(
          pref: SettingsService.subAssOverride,
          icon: Symbols.subtitles_rounded,
          title: t.subtitlingStyling.assOverride,
          subtitleBuilder: _assOverrideLabel,
          options: SubAssOverride.values.map((v) => DialogOption(value: v, title: _assOverrideLabel(v))).toList(),
        ),
        // Apple avfoundation VO: screen vs video-resolution basis.
        if (Platform.isIOS || Platform.isMacOS)
          SettingSelectionTile<SubtitleRenderResolution>(
            pref: SettingsService.subtitleRenderResolution,
            icon: Symbols.aspect_ratio_rounded,
            title: t.subtitlingStyling.renderResolution,
            subtitleBuilder: _renderResolutionLabel,
            options: const [
              SubtitleRenderResolution.screen,
              SubtitleRenderResolution.video,
            ].map((v) => DialogOption(value: v, title: _renderResolutionLabel(v))).toList(),
          ),
        // Android libass overlay: full or a fractional render scale (perf knob for
        // render-bound low-end TVs; heavy/animated signs raster faster at < 1).
        if (Platform.isAndroid)
          SettingSelectionTile<SubtitleRenderResolution>(
            pref: SettingsService.subtitleRenderResolution,
            icon: Symbols.aspect_ratio_rounded,
            title: t.subtitlingStyling.renderResolution,
            subtitleBuilder: _renderResolutionLabel,
            options: const [
              SubtitleRenderResolution.screen,
              SubtitleRenderResolution.threeQuarter,
              SubtitleRenderResolution.half,
              SubtitleRenderResolution.third,
              SubtitleRenderResolution.quarter,
            ].map((v) => DialogOption(value: v, title: _renderResolutionLabel(v))).toList(),
          ),
        SettingNumberTile(
          pref: SettingsService.subtitleFontSize,
          icon: Symbols.format_size_rounded,
          title: t.subtitlingStyling.fontSize,
          subtitleBuilder: (v) => '$v',
          labelText: t.subtitlingStyling.fontSize,
          suffixText: '',
        ),
        SettingColorTile(
          pref: SettingsService.subtitleTextColor,
          icon: Symbols.format_color_text_rounded,
          title: t.subtitlingStyling.textColor,
        ),
        SettingNumberTile(
          pref: SettingsService.subtitlePosition,
          icon: Symbols.vertical_align_bottom_rounded,
          title: t.subtitlingStyling.position,
          subtitleBuilder: _formatPosition,
          labelText: t.subtitlingStyling.position,
          suffixText: '%',
        ),
        if (!exoActive)
          SettingSwitchTile(
            pref: SettingsService.subtitleUseMargins,
            icon: Symbols.fit_screen_rounded,
            title: t.subtitlingStyling.useMargins,
            subtitle: t.subtitlingStyling.useMarginsDescription,
          ),
        if (exoActive)
          SettingSwitchTile(
            pref: SettingsService.subtitleAnchorToScreen,
            icon: Symbols.fit_screen_rounded,
            title: t.subtitlingStyling.anchorToScreen,
            subtitle: t.subtitlingStyling.anchorToScreenDescription,
          ),
        SettingSwitchTile(
          pref: SettingsService.subtitleBold,
          icon: Symbols.format_bold_rounded,
          title: t.subtitlingStyling.bold,
        ),
        SettingSwitchTile(
          pref: SettingsService.subtitleItalic,
          icon: Symbols.format_italic_rounded,
          title: t.subtitlingStyling.italic,
        ),
      ],
    ),

    SettingsGroup(
      title: t.subtitlingStyling.border,
      children: [
        SettingNumberTile(
          pref: SettingsService.subtitleBorderSize,
          icon: Symbols.border_style_rounded,
          title: t.subtitlingStyling.borderSize,
          subtitleBuilder: (v) => '$v',
          labelText: t.subtitlingStyling.borderSize,
          suffixText: '',
        ),
        SettingColorTile(
          pref: SettingsService.subtitleBorderColor,
          icon: Symbols.border_color_rounded,
          title: t.subtitlingStyling.borderColor,
        ),
      ],
    ),

    SettingsGroup(
      title: t.subtitlingStyling.background,
      children: [
        SettingNumberTile(
          pref: SettingsService.subtitleBackgroundOpacity,
          icon: Symbols.opacity_rounded,
          title: t.subtitlingStyling.backgroundOpacity,
          subtitleBuilder: (v) => '$v%',
          labelText: t.subtitlingStyling.backgroundOpacity,
          suffixText: '%',
        ),
        SettingColorTile(
          pref: SettingsService.subtitleBackgroundColor,
          icon: Symbols.format_color_fill_rounded,
          title: t.subtitlingStyling.backgroundColor,
        ),
      ],
    ),
    const SizedBox(height: 24),
  ];
}

/// Keeps the [_Stage] in sight while the page moves under it.
class _StageDelegate extends SliverPersistentHeaderDelegate {
  const _StageDelegate({required this.height, required this.scene, required this.tried});

  final double height;
  final MediaItem? scene;
  final ValueNotifier<SubtitleLook?> tried;

  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) =>
      _Stage(height: height, scene: scene, tried: tried);

  @override
  bool shouldRebuild(_StageDelegate old) => old.height != height || old.scene != scene || old.tried != tried;
}

/// A scene with subtitles as they are set at the moment, or would be in the
/// look that is pointed at.
class _Stage extends StatelessWidget {
  const _Stage({required this.height, required this.scene, required this.tried});

  final double height;
  final MediaItem? scene;
  final ValueNotifier<SubtitleLook?> tried;

  /// How many of the 720 parts of a picture's height the scene stands for:
  /// fewer than all, so that the words can be judged on a small screen.
  static const double _parts = 400;
  static const double _foot = 26;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    const inset = EdgeInsets.fromLTRB(16, 4, 16, 8);
    final inner = height - inset.vertical;
    final unit = inner / _parts;
    return ColoredBox(
      color: tk.bg,
      child: Padding(
        padding: inset,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: LayoutBuilder(
            builder: (context, constraints) => Stack(
              fit: StackFit.expand,
              children: [
                SubtitleScene(item: scene, width: constraints.maxWidth, height: inner),
                SettingsBuilder(
                  prefs: [
                    ...subtitleLookPrefs,
                    SettingsService.subtitleFontSize,
                    SettingsService.subtitleScale,
                    SettingsService.subtitlePosition,
                  ],
                  builder: (context) => ValueListenableBuilder(
                    valueListenable: tried,
                    builder: (context, tried, _) {
                      final settings = SettingsService.instance;
                      final place = settings.read(SettingsService.subtitlePosition) / 100;
                      return Padding(
                        padding: EdgeInsets.fromLTRB(16, 0, 16, math.max(0, inner - (inner - _foot * unit) * place)),
                        child: OverflowBox(
                          minWidth: 0,
                          minHeight: 0,
                          maxHeight: double.infinity,
                          alignment: place == 0 ? Alignment.topCenter : Alignment.bottomCenter,
                          child: SubtitleSample(
                            t.subtitleStyles.example,
                            look: tried ?? SubtitleLook.read(settings),
                            unit: unit,
                            size: SubtitleSample.sizeIn(settings),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
