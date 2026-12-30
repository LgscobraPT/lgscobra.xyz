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
import '../../profiles/avatar_cut.dart';
import '../../profiles/avatar_gallery.dart';
import '../../profiles/builtin_avatar.dart';
import '../../profiles/famous_faces.dart';
import '../../profiles/profile.dart';
import '../../profiles/profile_avatar.dart';
import '../../profiles/scene_cut.dart';
import '../../services/file_picker_service.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/app_logger.dart';
import '../../utils/snackbar_helper.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/focusable_tab_chip.dart';
import '../../widgets/horizontal_scroll_with_arrows.dart';
import 'viewer_accounts.dart';

enum _Section {
  characters,
  drawings,
  scenes,
  actors;

  String get label => switch (this) {
    characters => t.profiles.photoCharacters,
    scenes => t.profiles.photoTitles,
    actors => t.profiles.photoActors,
    drawings => t.profiles.photoDrawings,
  };
}

/// Pictures for a profile, in sections. Pops with the chosen one, as a profile
/// stores it: an address, a drawn picture's name, or the photo itself.
class AvatarPickerScreen extends StatefulWidget {
  const AvatarPickerScreen({super.key, this.profile, this.gallery});

  final Profile? profile;

  /// Where the pictures come from, when not from the profile's own account.
  @visibleForTesting
  final AvatarGallery? gallery;

  @override
  State<AvatarPickerScreen> createState() => _AvatarPickerScreenState();
}

class _AvatarPickerScreenState extends State<AvatarPickerScreen> {
  static const _gap = 18.0;

  /// Room for a circle to grow in without being cut off.
  static const _slack = 6.0;

  late final AvatarGallery _gallery = widget.gallery ?? AvatarGallery(titles: _titlesOfAccount);
  final _chips = {for (final section in _Section.values) section: FocusNode(debugLabel: 'photo_${section.name}')};
  final Map<String, Future<AvatarCut?>> _cuts = {};
  _Section _section = _Section.characters;

  @override
  void initState() {
    super.initState();
    _gallery.addListener(_onGallery);
    unawaited(_gallery.load());
  }

  @override
  void dispose() {
    _gallery.dispose();
    for (final node in _chips.values) {
      node.dispose();
    }
    super.dispose();
  }

  void _onGallery() => setState(() {});

  Future<List<AvatarTitle>> _titlesOfAccount() async {
    final account = accountOf(context.read<ActiveProfileProvider>(), widget.profile);
    final client = account == null ? null : await clientFor(context, account);
    if (client == null) throw StateError('No account to show pictures from');
    return client.fetchAvatarTitles();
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
    final compact = MediaQuery.sizeOf(context).width < 600;
    final size = compact ? 88.0 : 116.0;
    final edge = compact ? 20.0 : 48.0;
    final ownPhoto = FocusableButton(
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
    );
    return Scaffold(
      body: AuroraBackground(
        child: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: .start,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(edge, 20, edge, 0),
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
                    if (!compact) ...[const SizedBox(width: 16), ownPhoto],
                  ],
                ),
              ),
              if (compact) Padding(padding: EdgeInsets.fromLTRB(edge, 16, edge, 0), child: ownPhoto),
              _chipsRow(edge),
              Expanded(
                child: AnimatedSwitcher(
                  duration: tokens(context).fast,
                  child: CustomScrollView(
                    key: ValueKey(_section),
                    slivers: [
                      ...switch (_section) {
                        .characters => _characters(size, edge),
                        .scenes => _pictures(_gallery.scenes, size, edge, scene: true),
                        .actors => _pictures(_gallery.actors, size, edge),
                        .drawings => _drawings(size, edge),
                      },
                      SliverPadding(padding: EdgeInsets.only(bottom: 32 + MediaQuery.paddingOf(context).bottom)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chipsRow(double edge) {
    // A library without backdrops or cast has nothing to show there.
    final known = _gallery.libraryRead && !_gallery.libraryFailed;
    final sections = [
      for (final section in _Section.values)
        if (section == _section ||
            !known ||
            switch (section) {
              .scenes => _gallery.scenes.isNotEmpty,
              .actors => _gallery.actors.isNotEmpty,
              .characters || .drawings => true,
            })
          section,
    ];
    return SizedBox(
      height: 72,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: edge),
        itemCount: sections.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final section = sections[index];
          final node = _chips[section]!;
          return Center(
            child: FocusableTabChip(
              focusNode: node,
              label: section.label,
              isSelected: section == _section,
              onSelect: () => setState(() => _section = section),
              onNavigateLeft: index == 0 ? null : _chips[sections[index - 1]]!.requestFocus,
              onNavigateRight: index == sections.length - 1 ? null : _chips[sections[index + 1]]!.requestFocus,
              onNavigateDown: () => node.focusInDirection(TraversalDirection.down),
              onNavigateUp: () => node.focusInDirection(TraversalDirection.up),
            ),
          );
        },
      ),
    );
  }

  List<Widget> _characters(double size, double edge) {
    final shelves = [
      AvatarShelf(title: t.profiles.photoFromFilms, choices: FamousFaces.films),
      AvatarShelf(title: t.profiles.photoFromSeries, choices: FamousFaces.series),
      AvatarShelf(title: t.profiles.photoFromAnimation, choices: FamousFaces.animated),
      ..._gallery.characters,
    ];
    return [
      SliverList.builder(
        itemCount: shelves.length + (_gallery.hasMoreCharacters ? 1 : 0),
        itemBuilder: (context, index) {
          if (index < shelves.length) return _shelf(shelves[index], size, edge);
          // Whoever sees the end of the list gets more of it.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) unawaited(_gallery.loadMoreCharacters());
          });
          return Column(
            children: [for (var i = 0; i < (shelves.isEmpty ? 3 : 1); i++) _Waiting(size: size, edge: edge)],
          );
        },
      ),
    ];
  }

  Widget _shelf(AvatarShelf shelf, double size, double edge) => Column(
    key: ValueKey(shelf.title),
    crossAxisAlignment: .start,
    children: [
      _Heading(shelf.title, edge: edge),
      SizedBox(
        height: size + _Choice.labelRoom + 2 * _slack,
        child: HorizontalScrollWithArrows(
          builder: (controller) => ListView.separated(
            controller: controller,
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: edge, vertical: _slack),
            itemCount: shelf.choices.length,
            separatorBuilder: (_, _) => const SizedBox(width: _gap),
            itemBuilder: (_, index) => _picture(shelf.choices[index], size),
          ),
        ),
      ),
    ],
  );

  List<Widget> _pictures(List<AvatarChoice> choices, double size, double edge, {bool scene = false}) {
    if (choices.isEmpty) return [_gallery.libraryRead ? _unavailable(edge) : _waitingGrid(size, edge)];
    return [
      _grid(
        size: size,
        edge: edge,
        labelled: true,
        count: choices.length,
        itemBuilder: (index, size) => scene ? _scene(choices[index], size) : _picture(choices[index], size),
      ),
    ];
  }

  List<Widget> _drawings(double size, double edge) => [
    for (final group in BuiltinAvatarGroup.values) ...[
      SliverToBoxAdapter(
        child: _Heading(switch (group) {
          .heroes => t.profiles.photoHeroes,
          .animals => t.profiles.photoAnimals,
          .faces => t.profiles.photoFaces,
          .things => t.profiles.photoThings,
        }, edge: edge),
      ),
      _drawingsOf(BuiltinAvatar.of(group), size, edge),
    ],
  ];

  Widget _drawingsOf(List<BuiltinAvatar> avatars, double size, double edge) => _grid(
    size: size,
    edge: edge,
    count: avatars.length,
    itemBuilder: (index, size) => _Choice(
      size: size,
      label: null,
      onSelect: () => _choose(avatars[index].value),
      child: BuiltinAvatarImage(avatar: avatars[index], size: size),
    ),
  );

  Widget _picture(AvatarChoice choice, double size) => _Choice(
    size: size,
    label: choice.name,
    onSelect: () => _choose(choice.value),
    child: _pictureAt(choice.preview, size),
  );

  Widget _scene(AvatarChoice choice, double size) => FutureBuilder(
    // Kept, as the grid lets go of what is scrolled away.
    future: _cuts[choice.value] ??= SceneCut.of(choice.preview),
    builder: (context, snapshot) {
      final cut = snapshot.data;
      return _Choice(
        size: size,
        label: choice.name,
        onSelect: () => _choose(cut?.behind(choice.value) ?? choice.value),
        child: cut == null ? _blank : _pictureAt(cut.behind(choice.preview), size),
      );
    },
  );

  Widget _pictureAt(String value, double size) => AvatarPicture(
    value,
    size: size,
    pixels: (size * MediaQuery.devicePixelRatioOf(context)).round(),
    placeholder: _blank,
  );

  Widget get _blank => ColoredBox(color: tokens(context).surface, child: const SizedBox.expand());

  /// Circles from edge to edge: as many of about [size] as fit in a line.
  Widget _grid({
    required double size,
    required double edge,
    required int count,
    required Widget Function(int index, double size) itemBuilder,
    bool labelled = false,
  }) => SliverPadding(
    padding: EdgeInsets.fromLTRB(edge, _slack, edge, labelled ? 0 : 14),
    sliver: SliverLayoutBuilder(
      builder: (context, constraints) {
        final inLine = ((constraints.crossAxisExtent + _gap) / (size + _gap)).floor().clamp(1, 40);
        final side = (constraints.crossAxisExtent - (inLine - 1) * _gap) / inLine;
        return SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: inLine,
            crossAxisSpacing: _gap,
            mainAxisSpacing: labelled ? 14 : _gap,
            mainAxisExtent: side + (labelled ? _Choice.labelRoom : 0),
          ),
          itemCount: count,
          itemBuilder: (_, index) => itemBuilder(index, side),
        );
      },
    ),
  );

  Widget _waitingGrid(double size, double edge) => _grid(
    size: size,
    edge: edge,
    labelled: true,
    count: 24,
    itemBuilder: (_, size) => Align(
      alignment: Alignment.topCenter,
      child: ClipOval(
        child: SizedBox.square(dimension: size, child: _blank),
      ),
    ),
  );

  Widget _unavailable(double edge) => SliverPadding(
    padding: EdgeInsets.fromLTRB(edge, 16, edge, 8),
    sliver: SliverToBoxAdapter(
      child: Text(t.profiles.photosUnavailable, style: TextStyle(color: tokens(context).textMuted)),
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text, {required this.edge});

  final String text;
  final double edge;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(edge, 18, edge, 8),
    child: Text(
      text,
      maxLines: 1,
      overflow: .ellipsis,
      style: const TextStyle(fontSize: 19, fontWeight: .w700),
    ),
  );
}

/// The place of a shelf that is on its way.
class _Waiting extends StatelessWidget {
  const _Waiting({required this.size, required this.edge});

  final double size;
  final double edge;

  @override
  Widget build(BuildContext context) {
    final colour = tokens(context).surface;
    return Padding(
      padding: EdgeInsets.fromLTRB(edge, 18, 0, 0),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Container(
            width: 160,
            height: 18,
            decoration: BoxDecoration(color: colour, borderRadius: BorderRadius.circular(9)),
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: size + _Choice.labelRoom,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 14,
              separatorBuilder: (_, _) => const SizedBox(width: _AvatarPickerScreenState._gap),
              itemBuilder: (_, _) => Align(
                alignment: Alignment.topCenter,
                child: Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
                ),
              ),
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

  /// What the name under a circle takes.
  static const labelRoom = 30.0;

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
      // Its own border would take room and move the row.
      delegateFocusBorder: true,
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
