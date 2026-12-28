import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart' show FileType;
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_button.dart';
import '../../focus/focusable_wrapper.dart';
import '../../focus/input_mode_tracker.dart';
import '../../i18n/strings.g.dart';
import '../../profiles/active_profile_provider.dart';
import '../../profiles/builtin_avatar.dart';
import '../../profiles/profile.dart';
import '../../profiles/profile_avatar.dart';
import '../../services/file_picker_service.dart';
import '../../services/jellyfin_client.dart' show AvatarChoice;
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/app_logger.dart';
import '../../utils/media_image_helper.dart';
import '../../utils/snackbar_helper.dart';
import '../../widgets/app_icon.dart';
import 'viewer_accounts.dart';

/// Rows of pictures for a profile. Pops with the chosen one, as a profile
/// stores it: an address, a drawn picture's name, or the photo itself.
class AvatarPickerScreen extends StatefulWidget {
  const AvatarPickerScreen({super.key, this.profile});

  final Profile? profile;

  @override
  State<AvatarPickerScreen> createState() => _AvatarPickerScreenState();
}

class _AvatarPickerScreenState extends State<AvatarPickerScreen> {
  List<AvatarChoice> _characters = const [];
  List<AvatarChoice> _titles = const [];
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final account = accountOf(context.read<ActiveProfileProvider>(), widget.profile);
    try {
      final client = account == null ? null : await clientFor(context, account);
      final choices = await client?.fetchAvatarChoices();
      if (!mounted) return;
      setState(() {
        _characters = choices?.characters ?? const [];
        _titles = choices?.titles ?? const [];
        _failed = choices == null;
        _loading = false;
      });
    } catch (error, stackTrace) {
      appLogger.w('Profile pictures not loaded', error: error, stackTrace: stackTrace);
      if (!mounted) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  void _choose(String value) => Navigator.of(context).pop(value);

  Future<void> _pickOwnPhoto() async {
    try {
      final result = await FilePickerService.instance.pickFiles(type: FileType.image, withData: true);
      final file = result?.files.firstOrNull;
      if (file == null) return;
      final bytes = file.bytes ?? await File(file.path!).readAsBytes();
      final photo = await squarePhoto(bytes);
      if (mounted) _choose(ProfileAvatar.encodePhoto(photo));
    } catch (error, stackTrace) {
      appLogger.w('Chosen photo could not be read', error: error, stackTrace: stackTrace);
      if (mounted) showErrorSnackBar(context, t.profiles.photoUnreadable);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final compact = MediaQuery.sizeOf(context).width < 600;
    final size = compact ? 88.0 : 116.0;
    final edge = compact ? 20.0 : 48.0;
    return Scaffold(
      body: AuroraBackground(
        child: SafeArea(
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(edge, 20, edge, 8),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    children: [
                      FocusableButton(
                        useBackgroundFocus: true,
                        onPressed: () => Navigator.of(context).pop(),
                        child: GlassButton(
                          onPressed: () => Navigator.of(context).pop(),
                          size: 44,
                          round: true,
                          tooltip: t.common.back,
                          child: const AppIcon(Symbols.arrow_back_rounded, fill: 1),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Text(
                          t.profiles.choosePhoto,
                          style: TextStyle(fontSize: compact ? 24 : 32, fontWeight: .w700, letterSpacing: -0.5),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(edge, 16, edge, 8),
                sliver: SliverToBoxAdapter(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FocusableButton(
                      autofocus: true,
                      onPressed: _pickOwnPhoto,
                      child: AuroraButton(
                        onPressed: _pickOwnPhoto,
                        child: Row(
                          mainAxisSize: .min,
                          children: [
                            const AppIcon(Symbols.add_photo_alternate_rounded, fill: 1),
                            const SizedBox(width: 10),
                            Text(t.profiles.pickOwnPhoto),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (_loading)
                const SliverPadding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  sliver: SliverToBoxAdapter(child: Center(child: CircularProgressIndicator())),
                )
              else if (_failed)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(edge, 16, edge, 8),
                  sliver: SliverToBoxAdapter(
                    child: Text(t.profiles.photosUnavailable, style: TextStyle(color: tk.textMuted)),
                  ),
                ),
              if (_characters.isNotEmpty) _serverRow(t.profiles.photoCharacters, _characters, size, edge),
              if (_titles.isNotEmpty) _serverRow(t.profiles.photoTitles, _titles, size, edge),
              _row(
                t.profiles.photoSymbols,
                size: size,
                edge: edge,
                count: BuiltinAvatar.values.length,
                itemBuilder: (index) {
                  final avatar = BuiltinAvatar.values[index];
                  return _Choice(
                    size: size,
                    label: null,
                    onSelect: () => _choose(avatar.value),
                    child: BuiltinAvatarImage(avatar: avatar, size: size),
                  );
                },
              ),
              const SliverPadding(padding: EdgeInsets.only(bottom: 32)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _serverRow(String title, List<AvatarChoice> choices, double size, double edge) => _row(
    title,
    size: size,
    edge: edge,
    labelled: true,
    count: choices.length,
    itemBuilder: (index) {
      final choice = choices[index];
      final pixels = (size * MediaQuery.devicePixelRatioOf(context)).round();
      return _Choice(
        size: size,
        label: choice.name,
        onSelect: () => _choose(choice.imageUrl),
        child: Image(
          image: MediaImageHelper.serverArtworkProvider(
            imageUrl: choice.imageUrl,
            memWidth: pixels,
            memHeight: pixels * 3 ~/ 2,
          ),
          fit: BoxFit.cover,
          alignment: const Alignment(0, -0.7),
          errorBuilder: (_, _, _) => ColoredBox(color: tokens(context).surface),
        ),
      );
    },
  );

  Widget _row(
    String title, {
    required double size,
    required double edge,
    required int count,
    required Widget Function(int index) itemBuilder,
    bool labelled = false,
  }) {
    return SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(edge, 26, edge, 12),
            child: Text(title, style: const TextStyle(fontSize: 19, fontWeight: .w700)),
          ),
          SizedBox(
            height: size + (labelled ? 46 : 16),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: edge),
              clipBehavior: Clip.none,
              itemCount: count,
              separatorBuilder: (_, _) => const SizedBox(width: 18),
              itemBuilder: (_, index) => itemBuilder(index),
            ),
          ),
        ],
      ),
    );
  }
}

/// Centre square of [bytes], small enough to live in the profile.
Future<Uint8List> squarePhoto(Uint8List bytes, {int side = 224}) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  // Decoded near the size needed: a phone photo is tens of megapixels.
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (width, height) {
      final scale = side / (width < height ? width : height);
      if (scale >= 1) return ui.TargetImageSize(width: width, height: height);
      return ui.TargetImageSize(width: (width * scale).ceil(), height: (height * scale).ceil());
    },
  );
  final source = (await codec.getNextFrame()).image;
  final shortest = source.width < source.height ? source.width : source.height;
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    source,
    Rect.fromCenter(
      center: Offset(source.width / 2, source.height / 2),
      width: shortest.toDouble(),
      height: shortest.toDouble(),
    ),
    Rect.fromLTWH(0, 0, side.toDouble(), side.toDouble()),
    Paint()..filterQuality = FilterQuality.medium,
  );
  final picture = recorder.endRecording();
  final square = await picture.toImage(side, side);
  final png = await square.toByteData(format: ui.ImageByteFormat.png);
  source.dispose();
  picture.dispose();
  square.dispose();
  codec.dispose();
  return png!.buffer.asUint8List();
}

class _Choice extends StatefulWidget {
  const _Choice({required this.size, required this.label, required this.onSelect, required this.child});

  final double size;
  final String? label;
  final VoidCallback onSelect;
  final Widget child;

  @override
  State<_Choice> createState() => _ChoiceState();
}

class _ChoiceState extends State<_Choice> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final lit = _hovered || (_focused && InputModeTracker.isKeyboardMode(context));
    return FocusableWrapper(
      disableScale: true,
      focusColor: Colors.transparent,
      descendantsAreFocusable: false,
      semanticLabel: widget.label,
      onSelect: widget.onSelect,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onSelect,
          child: SizedBox(
            width: widget.size,
            child: Column(
              children: [
                AnimatedScale(
                  scale: lit ? 1.06 : 1,
                  duration: tk.fast,
                  child: Container(
                    width: widget.size,
                    height: widget.size,
                    foregroundDecoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(width: 3, color: lit ? tk.accent : Colors.transparent),
                    ),
                    child: ClipOval(child: widget.child),
                  ),
                ),
                if (widget.label case final label?) ...[
                  const SizedBox(height: 8),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: .ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5, color: lit ? tk.text : tk.textMuted),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
