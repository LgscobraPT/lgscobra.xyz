import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../../i18n/app_locale_utils.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../media/media_person.dart';
import '../../../media/media_role.dart';
import '../../../media/media_server_client.dart';
import '../../../models/catalog/catalog_item.dart';
import '../../../theme/aurora.dart';
import '../../../utils/app_logger.dart';
import '../../../utils/media_server_http_client.dart';
import '../../../watchlist/watchlist.dart';
import '../../../watchlist/watchlist_entry.dart';
import '../../app_icon.dart';
import '../../optimized_media_image.dart';
import 'pause_cast_panel.dart';

const Color _soft = Color(0x9EFFFFFF);

/// Somebody of the cast: when they were born, and what else of theirs is on
/// the server. Choosing a title saves it for later, so that nobody loses the
/// film they are in the middle of.
class PausePersonView extends StatefulWidget {
  const PausePersonView({
    super.key,
    required this.person,
    required this.current,
    required this.client,
    required this.touch,
    required this.backNode,
    required this.onBack,
  });

  final MediaRole person;

  /// What is paused, and so not listed.
  final MediaItem current;
  final MediaServerClient? client;
  final bool touch;
  final FocusNode backNode;
  final VoidCallback onBack;

  @override
  State<PausePersonView> createState() => _PausePersonViewState();
}

class _PausePersonViewState extends State<PausePersonView> {
  static const int _most = 100;

  final AbortController _abort = AbortController();
  MediaPersonDetails _details = MediaPersonDetails.empty;
  List<MediaItem>? _titles;

  /// Titles on their way onto the list, shown as saved already.
  final Set<String> _saving = {};

  @override
  void initState() {
    super.initState();
    unawaited(_loadDetails());
    unawaited(_loadTitles());
  }

  @override
  void dispose() {
    _abort.abort();
    super.dispose();
  }

  Future<void> _loadDetails() async {
    final details = await _ask((client, id) => client.fetchPersonDetails(id, abort: _abort));
    if (mounted && details != null) setState(() => _details = details);
  }

  Future<void> _loadTitles() async {
    final page = await _ask((client, id) => client.fetchPersonMediaPage(id, start: 0, size: _most, abort: _abort));
    if (!mounted) return;
    final current = widget.current.kind == MediaKind.episode ? widget.current.grandparentId : widget.current.id;
    setState(() => _titles = [...?page?.items.where((title) => title.id != current)]);
  }

  /// Null when the server cannot say; the pause screen then shows less.
  Future<T?> _ask<T>(Future<T> Function(MediaServerClient client, String id) question) async {
    final client = widget.client;
    final id = widget.person.id;
    if (client == null || id == null) return null;
    try {
      return await question(client, id);
    } catch (error, stackTrace) {
      if (!_abort.isAborted) appLogger.w('Pause screen: person not loaded', error: error, stackTrace: stackTrace);
      return null;
    }
  }

  Future<void> _toggle(Watchlist list, MediaItem title) async {
    final entry = WatchlistEntry.fromLibrary(title);
    if (list.contains(entry)) {
      list.remove(entry);
      return;
    }
    if (!_saving.add(title.id)) return;
    setState(() {});
    // With its ids, the title's own page and an imported list know it too.
    var ids = const CatalogItemIds();
    try {
      if (widget.client case final client?) {
        ids = CatalogItemIds.fromExternal(await client.fetchExternalIds(title.id));
      }
    } catch (error) {
      appLogger.d('Saved for later by its name only', error: error);
    }
    list.addAll([entry.copyWith(ids: ids)]);
    _saving.remove(title.id);
    if (mounted) setState(() {});
  }

  String? get _born {
    final born = _details.birthDate;
    if (born == null) return null;
    final locale = LocaleSettings.currentLocale.intlLocaleName;
    final date = (widget.touch ? DateFormat.yMMMd(locale) : DateFormat.yMMMMd(locale)).format(born);
    // A phone has no room for both.
    final age = _details.deathDate == null && !widget.touch ? _details.ageOn(DateTime.now()) : null;
    return '${t.discover.person.born}: ${age == null ? date : t.discover.person.dateWithAge(date: date, age: age)}';
  }

  @override
  Widget build(BuildContext context) {
    final person = widget.person;
    final part = person.role;
    final titles = _titles;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            PauseRoundButton(
              icon: Symbols.arrow_back_rounded,
              meaning: t.common.back,
              onTap: widget.onBack,
              focusNode: widget.backNode,
            ),
            const SizedBox(width: 8),
            PauseFace(
              name: person.tag,
              imagePath: person.thumbPath,
              client: widget.client,
              size: widget.touch ? 52 : 76,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    person.tag,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: widget.touch ? 16 : 20,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (part != null && part.isNotEmpty) _line(part),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 200),
                    alignment: Alignment.topLeft,
                    child: _born == null
                        ? const SizedBox(width: double.infinity)
                        : FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: _line(_born!)),
                  ),
                ],
              ),
            ),
          ],
        ),
        SizedBox(height: widget.touch ? 8 : 18),
        Padding(
          padding: const EdgeInsets.only(left: PauseRow.inset),
          child: Text(
            t.pauseScreen.more(name: person.tag),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ),
        Expanded(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            child: titles == null
                ? const _Waiting()
                : titles.isEmpty
                ? Align(
                    alignment: Alignment.topLeft,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(PauseRow.inset, 12, 0, 0),
                      child: _line(t.pauseScreen.nothingElse, lines: 3),
                    ),
                  )
                : _buildTitles(titles),
          ),
        ),
      ],
    );
  }

  Widget _buildTitles(List<MediaItem> titles) {
    final list = context.watch<Watchlist?>();
    return PauseFadingEdges(
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: PauseFadingEdges.reach),
        itemCount: titles.length,
        itemBuilder: (context, index) {
          final title = titles[index];
          final saved = _saving.contains(title.id) || (list?.contains(WatchlistEntry.fromLibrary(title)) ?? false);
          final action = saved ? t.explore.removeFromWatchlist : t.explore.addToWatchlist;
          return PauseRow(
            meaning: '${title.title ?? ''}, $action',
            tooltip: list == null ? null : action,
            checked: saved,
            onTap: list == null ? null : () => unawaited(_toggle(list, title)),
            builder: (context, lit) => _TitleLine(
              title: title,
              client: widget.client,
              saved: saved,
              lit: lit,
              savable: list != null,
              touch: widget.touch,
            ),
          );
        },
      ),
    );
  }

  Widget _line(String text, {int lines = 1}) => Padding(
    padding: const EdgeInsets.only(top: 2),
    child: Text(
      text,
      maxLines: lines,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(color: _soft, fontSize: 13, height: 1.35),
    ),
  );
}

class _TitleLine extends StatelessWidget {
  const _TitleLine({
    required this.title,
    required this.client,
    required this.saved,
    required this.lit,
    required this.savable,
    required this.touch,
  });

  final MediaItem title;
  final MediaServerClient? client;
  final bool saved;
  final bool lit;
  final bool savable;
  final bool touch;

  @override
  Widget build(BuildContext context) {
    final width = touch ? 34.0 : 44.0;
    final facts = [
      if (title.year case final year?) '$year',
      title.kind == MediaKind.show ? t.discover.tvShow : t.discover.movie,
    ].join(' · ');
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: OptimizedMediaImage.poster(
            client: client,
            imagePath: title.thumbPath,
            width: width,
            height: width * 1.5,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title.title ?? '',
                maxLines: touch ? 1 : 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.25, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  if (title.isWatched) ...[
                    AppIcon(Symbols.check_circle_rounded, fill: 1, color: activeBlue.withValues(alpha: 0.9), size: 14),
                    const SizedBox(width: 5),
                  ],
                  Expanded(
                    child: Text(
                      facts,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: _soft, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (savable) ...[
          const SizedBox(width: 8),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            switchInCurve: Curves.easeOutBack,
            transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: child),
            child: AppIcon(
              saved ? Symbols.bookmark_added_rounded : Symbols.bookmark_add_rounded,
              key: ValueKey(saved),
              fill: saved ? 1 : 0,
              color: saved ? activeBlue : Colors.white.withValues(alpha: lit ? 0.95 : 0.5),
              size: 22,
            ),
          ),
        ],
      ],
    );
  }
}

/// Where the titles will be.
class _Waiting extends StatelessWidget {
  const _Waiting();

  @override
  Widget build(BuildContext context) {
    Widget block(double width, double height) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(height > 20 ? 8 : 5),
      ),
    );
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(PauseRow.inset, PauseFadingEdges.reach + 7, 0, 0),
      children: [
        for (final width in [150.0, 110.0, 130.0])
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Row(
              children: [
                block(44, 66),
                const SizedBox(width: 14),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [block(width, 13), const SizedBox(height: 9), block(70, 11)],
                ),
              ],
            ),
          ),
      ],
    );
  }
}
