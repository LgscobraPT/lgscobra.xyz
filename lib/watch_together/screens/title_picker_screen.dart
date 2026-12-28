import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_button.dart';
import '../../focus/focusable_text_field.dart';
import '../../focus/focusable_wrapper.dart';
import '../../focus/key_event_utils.dart';
import '../../i18n/strings.g.dart';
import '../../media/media_item.dart';
import '../../media/ids.dart';
import '../../media/media_item_types.dart';
import '../../media/search_hit.dart';
import '../../mixins/mounted_set_state_mixin.dart';
import '../../providers/discover_provider.dart';
import '../../providers/hidden_libraries_provider.dart';
import '../../providers/multi_server_provider.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/app_logger.dart';
import '../../utils/media_image_helper.dart';
import '../../utils/platform_detector.dart';
import '../../utils/provider_extensions.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/focusable_tab_chip.dart';
import '../../widgets/optimized_media_image.dart';
import '../services/tonight_titles.dart';

/// Films and series to watch together: the home page's rows as tabs, or a
/// search. Pops with the chosen [MediaItem].
class TitlePickerScreen extends StatefulWidget {
  const TitlePickerScreen({super.key});

  @override
  State<TitlePickerScreen> createState() => _TitlePickerScreenState();
}

class _TitlePickerScreenState extends State<TitlePickerScreen> with MountedSetStateMixin {
  final _query = TextEditingController();
  final _queryFocus = FocusNode(debugLabel: 'TitlePickerSearch');
  Timer? _debounce;
  int _tab = 0;
  int _searches = 0;

  /// What the search found; null while none is on.
  List<MediaItem>? _found;
  bool _searching = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    _queryFocus.dispose();
    super.dispose();
  }

  void _queryChanged(String text) {
    _debounce?.cancel();
    final query = text.trim();
    final run = ++_searches;
    if (query.isEmpty) {
      setState(() {
        _found = null;
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    _debounce = Timer(const Duration(milliseconds: 300), () => unawaited(_search(query, run)));
  }

  Future<void> _search(String query, int run) async {
    var found = const <MediaItem>[];
    try {
      final service = context.read<MultiServerProvider>().aggregationService;
      final hidden = context.read<HiddenLibrariesProvider>();
      await hidden.ensureInitialized();
      final result = await service.searchAcrossServers(query, hiddenLibraryKeys: hidden.hiddenLibraryKeys);
      found = [
        for (final hit in result.hits)
          if (hit case MediaSearchHit(:final item) when item.isMovie || item.isShow || item.isEpisode) item,
      ];
    } catch (error, stackTrace) {
      appLogger.w('WatchTogether: title search failed', error: error, stackTrace: stackTrace);
    }
    if (run != _searches) return;
    setStateIfMounted(() {
      _found = found;
      _searching = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final size = MediaQuery.sizeOf(context);
    final compact = size.width < 600;
    final edge = compact ? 20.0 : PlatformDetector.desktopPageGutter;
    final shelves = tonightShelves(context.watch<DiscoverProvider?>());
    final tab = _tab.clamp(0, shelves.isEmpty ? 0 : shelves.length - 1);
    final found = _found;
    final items = found ?? (shelves.isEmpty ? const <MediaItem>[] : shelves[tab].items);

    return Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) => handleBackKeyNavigation(context, event),
      child: Scaffold(
        body: AuroraBackground(
          child: SafeArea(
            bottom: false,
            child: CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(edge, 20, edge, 18),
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
                            t.watchTogether.tonight,
                            maxLines: 2,
                            style: TextStyle(
                              fontSize: compact ? 24 : 32,
                              height: 1.15,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: edge),
                  sliver: SliverToBoxAdapter(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: FocusableTextField(
                          controller: _query,
                          focusNode: _queryFocus,
                          textInputAction: TextInputAction.search,
                          onChanged: _queryChanged,
                          decoration: InputDecoration(
                            hintText: t.watchTogether.searchLibrary,
                            prefixIcon: const AppIcon(Symbols.search_rounded),
                            suffixIcon: _query.text.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: t.common.clear,
                                    icon: const AppIcon(Symbols.close_rounded),
                                    onPressed: () {
                                      _query.clear();
                                      _queryChanged('');
                                    },
                                  ),
                            filled: true,
                            fillColor: tk.text.withValues(alpha: 0.07),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(26),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (found == null && shelves.length > 1)
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 72,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: EdgeInsets.symmetric(horizontal: edge),
                        itemCount: shelves.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (context, i) => Center(
                          child: FocusableTabChip(
                            label: shelves[i].name,
                            isSelected: i == tab,
                            onSelect: () => setState(() => _tab = i),
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  const SliverToBoxAdapter(child: SizedBox(height: 24)),
                if (items.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 72),
                      child: Center(
                        child: _searching
                            ? const CircularProgressIndicator()
                            : Text(
                                found == null ? t.watchTogether.searchToChoose : t.messages.noResultsFound,
                                style: TextStyle(color: tk.textMuted, fontSize: 15),
                              ),
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(edge, 4, edge, 40),
                    sliver: SliverGrid.builder(
                      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: compact ? 130 : 176,
                        mainAxisSpacing: compact ? 14 : 20,
                        crossAxisSpacing: compact ? 12 : 18,
                        // The poster, then one line under it.
                        childAspectRatio: compact ? 0.575 : 0.595,
                      ),
                      itemCount: items.length,
                      itemBuilder: (context, i) => _PosterChoice(
                        key: ValueKey(items[i].globalKey),
                        item: items[i],
                        onChosen: () => Navigator.of(context).pop(items[i]),
                      ),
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

class _PosterChoice extends StatefulWidget {
  const _PosterChoice({super.key, required this.item, required this.onChosen});

  final MediaItem item;
  final VoidCallback onChosen;

  @override
  State<_PosterChoice> createState() => _PosterChoiceState();
}

class _PosterChoiceState extends State<_PosterChoice> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final item = widget.item;
    final title = item.grandparentTitle ?? item.displayTitle;
    return FocusableWrapper(
      borderRadius: 12,
      descendantsAreFocusable: false,
      semanticLabel: title,
      onSelect: widget.onChosen,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onChosen,
          child: AnimatedScale(
            scale: _hovered ? 1.04 : 1,
            duration: tk.normal,
            curve: Curves.easeOut,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: LayoutBuilder(
                      builder: (context, constraints) => OptimizedMediaImage(
                        client: context.tryGetMediaClientForServer(serverIdOrNull(item.serverId)),
                        imagePath: tonightPoster(item),
                        width: constraints.maxWidth,
                        height: constraints.maxHeight,
                        imageType: ImageType.poster,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, height: 1.3, fontWeight: FontWeight.w600, color: tk.text),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
