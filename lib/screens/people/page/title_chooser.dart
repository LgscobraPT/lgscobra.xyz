import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/focusable_text_field.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../media/media_server_client.dart';
import '../../../theme/mono_tokens.dart';
import '../../../utils/app_logger.dart';
import '../../../utils/media_image_helper.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/growing_card.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../../widgets/pill_input_decoration.dart';

typedef TitleSearch = Future<List<MediaItem>> Function(String words);

/// Films and series to choose one from: [suggestions], or what is searched for.
class TitleChooser extends StatefulWidget {
  const TitleChooser({
    super.key,
    required this.client,
    required this.suggestions,
    required this.onPick,
    required this.grid,
    this.search,
    this.hidden = const [],
    this.edge = 24,
    this.fieldWidth = double.infinity,
  });

  final MediaServerClient? client;
  final List<MediaItem> suggestions;
  final ValueChanged<MediaItem> onPick;
  final SliverGridDelegate grid;

  /// Replaces the server in tests.
  final TitleSearch? search;

  /// Ids of those that are not to be chosen again.
  final List<String> hidden;
  final double edge;
  final double fieldWidth;

  @override
  State<TitleChooser> createState() => _TitleChooserState();
}

class _TitleChooserState extends State<TitleChooser> {
  final TextEditingController _words = TextEditingController();
  Timer? _soon;
  List<MediaItem>? _results;
  int _asked = 0;

  @override
  void dispose() {
    _soon?.cancel();
    _words.dispose();
    super.dispose();
  }

  Future<List<MediaItem>> _find(String words) async =>
      await (widget.search?.call(words) ?? widget.client?.searchItems(words, limit: 24)) ?? const [];

  void _search(String words) {
    _soon?.cancel();
    final asked = ++_asked;
    if (words.trim().length < 2) {
      setState(() => _results = null);
      return;
    }
    _soon = Timer(const Duration(milliseconds: 280), () async {
      try {
        final found = await _find(words.trim());
        if (!mounted || asked != _asked) return;
        setState(
          () => _results = [
            for (final title in found)
              if (title.kind == MediaKind.movie || title.kind == MediaKind.show) title,
          ],
        );
      } catch (error, stackTrace) {
        appLogger.w('Titles could not be searched', error: error, stackTrace: stackTrace);
        if (mounted && asked == _asked) setState(() => _results = const []);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final titles = [
      for (final title in _results ?? widget.suggestions)
        if (!widget.hidden.contains(title.id)) title,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(widget.edge, 6, widget.edge, 16),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: widget.fieldWidth),
              child: FocusableTextField(
                controller: _words,
                autofocus: true,
                onChanged: _search,
                textInputAction: TextInputAction.search,
                decoration: pillInputDecoration(
                  context,
                  hintText: t.people.look.search,
                  prefixIcon: const AppIcon(Symbols.search_rounded),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: titles.isEmpty
              ? Padding(
                  padding: EdgeInsets.all(widget.edge),
                  child: Text(
                    _results == null ? '' : t.people.look.nothingFound,
                    style: TextStyle(color: tokens(context).textMuted, fontSize: 15),
                  ),
                )
              : GridView.builder(
                  padding: EdgeInsets.fromLTRB(widget.edge, 0, widget.edge, 24),
                  gridDelegate: widget.grid,
                  itemCount: titles.length,
                  itemBuilder: (context, i) => CardPressable(
                    key: ValueKey(titles[i].id),
                    label: titles[i].displayTitle,
                    radius: 12,
                    onTap: () => widget.onPick(titles[i]),
                    builder: (context, lit) => LayoutBuilder(
                      builder: (context, constraints) => TitlePoster(
                        client: widget.client,
                        title: titles[i],
                        width: constraints.maxWidth.isFinite ? constraints.maxWidth : 122,
                        lit: lit,
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

class TitlePoster extends StatelessWidget {
  const TitlePoster({super.key, required this.client, required this.title, required this.width, required this.lit});

  final MediaServerClient? client;
  final MediaItem? title;
  final double width;
  final bool lit;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: width * 1.5,
    foregroundDecoration: BoxDecoration(
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: tokens(context).text.withValues(alpha: lit ? 0.6 : 0.12), width: 1.5),
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: OptimizedMediaImage(
        client: client,
        imagePath: title?.thumbPath,
        width: width,
        height: width * 1.5,
        imageType: ImageType.poster,
      ),
    ),
  );
}
