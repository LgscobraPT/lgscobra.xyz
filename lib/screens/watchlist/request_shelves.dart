import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../focus/focusable_button.dart';
import '../../focus/focusable_wrapper.dart';
import '../../i18n/server_names.dart';
import '../../i18n/strings.g.dart';
import '../../models/catalog/catalog_item.dart';
import '../../services/catalog/seerr_catalog_source.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/platform_detector.dart';
import '../../watchlist/watchlist_entry.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/home_stage.dart';
import '../../widgets/horizontal_scroll_with_arrows.dart';
import '../../widgets/optimized_media_image.dart';
import 'add_titles_screen.dart';
import 'wanted_title.dart';

/// A named row that scrolls sideways.
class RequestShelf extends StatelessWidget {
  const RequestShelf({
    super.key,
    required this.title,
    required this.height,
    required this.count,
    required this.itemBuilder,
    this.onSeeAll,
  });

  final String title;
  final double height;
  final int count;
  final Widget Function(BuildContext context, int index) itemBuilder;
  final VoidCallback? onSeeAll;

  /// Room for a card to grow in under the mouse.
  static const _slack = 8.0;

  @override
  Widget build(BuildContext context) {
    final gutter = PlatformDetector.pageGutter(context);
    final tk = tokens(context);
    return Padding(
      padding: const EdgeInsets.only(top: 32),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter),
            child: Row(
              children: [
                Flexible(child: WatchlistHeading(title)),
                if (onSeeAll case final seeAll?) ...[
                  const SizedBox(width: 14),
                  FocusableButton(
                    onPressed: seeAll,
                    child: WantedHover(
                      onTap: seeAll,
                      child: Row(
                        mainAxisSize: .min,
                        children: [
                          Text(
                            t.common.viewAll,
                            style: TextStyle(color: tk.textMuted, fontSize: 14, fontWeight: FontWeight.w600),
                          ),
                          AppIcon(Symbols.chevron_right_rounded, size: 20, color: tk.textMuted),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14 - _slack),
          SizedBox(
            height: height + 2 * _slack,
            child: HorizontalScrollWithArrows(
              builder: (controller) => ListView.separated(
                controller: controller,
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: gutter, vertical: _slack),
                itemCount: count,
                separatorBuilder: (_, _) => const SizedBox(width: 16),
                itemBuilder: itemBuilder,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A row of titles to ask for. With [ranked] each stands beside its place.
class TitleShelf extends StatelessWidget {
  const TitleShelf({
    super.key,
    required this.title,
    required this.items,
    required this.onServer,
    this.noteOf,
    this.ranked = false,
    this.onSeeAll,
    this.onNavigateLeft,
  });

  final String title;
  final List<CatalogItem> items;
  final bool Function(WatchlistEntry entry) onServer;
  final String? Function(CatalogItem item)? noteOf;
  final bool ranked;
  final VoidCallback? onSeeAll;
  final VoidCallback? onNavigateLeft;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 720;
    final width = compact ? 132.0 : 168.0;
    return RequestShelf(
      title: title,
      height: WantedTitleCard.heightFor(context, width),
      count: items.length,
      onSeeAll: onSeeAll,
      itemBuilder: (context, index) {
        final entry = WatchlistEntry.fromCatalogItem(items[index]);
        final card = SizedBox(
          width: width,
          child: WantedTitleCard(
            key: ValueKey(items[index].identityKey),
            entry: entry,
            onServer: onServer(entry),
            note: noteOf?.call(items[index]),
            onNavigateLeft: index == 0 ? onNavigateLeft : null,
          ),
        );
        if (!ranked) return card;
        return Row(
          crossAxisAlignment: .start,
          children: [
            _Place(index + 1, height: width * 1.5),
            card,
          ],
        );
      },
    );
  }
}

/// A big number that the poster beside it slightly covers.
class _Place extends StatelessWidget {
  const _Place(this.place, {required this.height});

  final int place;
  final double height;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final digits = '$place'.length;
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        width: height * (digits == 1 ? 0.40 : 0.74),
        child: OverflowBox(
          minWidth: 0,
          minHeight: 0,
          maxWidth: double.infinity,
          maxHeight: double.infinity,
          alignment: Alignment.bottomRight,
          child: Transform.translate(
            offset: Offset(height * 0.03, height * 0.09),
            child: ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (bounds) => LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [tk.auroraLine.colors.last, tk.auroraColors.first],
                stops: const [0.2, 0.9],
              ).createShader(bounds),
              child: Text(
                '$place',
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: height * 0.74,
                  height: 1,
                  fontWeight: FontWeight.w900,
                  letterSpacing: digits == 1 ? 0 : -height * 0.06,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Genres to look through, each with a picture of one of its titles.
class GenreShelf extends StatelessWidget {
  const GenreShelf({super.key, required this.genres, required this.onSelected, this.onNavigateLeft});

  final List<CatalogGenre> genres;
  final ValueChanged<CatalogGenre> onSelected;
  final VoidCallback? onNavigateLeft;

  static const _width = 208.0;
  static const _height = 117.0;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return RequestShelf(
      title: t.requests.byGenre,
      height: _height,
      count: genres.length,
      itemBuilder: (context, index) {
        final genre = genres[index];
        void select() => onSelected(genre);
        return SizedBox(
          width: _width,
          child: FocusableWrapper(
            semanticLabel: serverNameInAppLanguage(genre.name),
            borderRadius: tk.radiusMd,
            onSelect: select,
            onNavigateLeft: index == 0 ? onNavigateLeft : null,
            child: WantedHover(
              onTap: select,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(tk.radiusMd),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    DecoratedBox(decoration: BoxDecoration(gradient: tk.aurora)),
                    if (genre.pictureUrl case final url?)
                      OptimizedMediaImage(imagePath: url, width: _width, height: _height, alignment: kBackdropFocus),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomLeft,
                          end: Alignment.topRight,
                          colors: [
                            tk.auroraColors.first.withValues(alpha: 0.95),
                            tk.auroraColors[1].withValues(alpha: 0.25),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 14,
                      right: 14,
                      bottom: 12,
                      child: Text(
                        serverNameInAppLanguage(genre.name),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: tk.onAurora, fontSize: 17, height: 1.15, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
