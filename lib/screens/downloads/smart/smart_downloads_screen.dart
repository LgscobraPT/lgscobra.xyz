import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../../focus/key_event_utils.dart';
import '../../../i18n/strings.g.dart';
import '../../../providers/download_provider.dart';
import '../../../services/settings_service.dart';
import '../../../smart_downloads/smart_downloads.dart';
import '../../../theme/aurora.dart';
import '../../../theme/mono_tokens.dart';
import '../../../utils/formatters.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/app_menu.dart';
import '../../../widgets/focusable_list_tile.dart';
import '../../../widgets/settings_section.dart';
import 'episode_belt.dart';
import 'smart_contents.dart';
import 'smart_downloads_card.dart' show seriesPicturesOf, smartClientOf;
import 'smart_episode_tile.dart';
import 'space_line.dart';

void openSmartDownloads(BuildContext context) =>
    unawaited(Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SmartDownloadsScreen())));

int? smartLimitOf(SmartDownloads smart) => switch (smart.limitInGigabytes) {
  final gigabytes? => gigabytes * SmartDownloads.gigabyte,
  null => null,
};

String _sizeText(int gigabytes) => '$gigabytes GB';

/// Why there is no more, or null where nothing has to be said.
String? _noteOf(SmartDownloads smart, SmartContents contents) => switch (smart.hold) {
  SmartHold.wifi when contents.ready.isEmpty => t.smartDownloads.allOnWifi,
  SmartHold.wifi => t.smartDownloads.restOnWifi,
  SmartHold.server => t.smartDownloads.serverAway,
  SmartHold.device => t.smartDownloads.deviceFull,
  SmartHold.limit => t.smartDownloads.fits(size: _sizeText(smart.limitInGigabytes ?? 0)),
  SmartHold.nothing => null,
};

/// Everything the smart downloads hold, and how they go about it.
class SmartDownloadsScreen extends StatelessWidget {
  const SmartDownloadsScreen({super.key});

  static const _edge = 20.0;

  @override
  Widget build(BuildContext context) {
    final isOn = context.select<SmartDownloads, bool>((smart) => smart.isOn);
    final padding = MediaQuery.paddingOf(context);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) => handleBackKeyNavigation(context, event),
      child: Scaffold(
        body: AuroraBackground(
          child: AnimatedSwitcher(
            duration: tokens(context).expressive,
            child: CustomScrollView(
              key: ValueKey(isOn),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(_edge, padding.top + 14, _edge, 0),
                  sliver: SliverToBoxAdapter(child: _Header(isOn: isOn)),
                ),
                if (isOn) ..._buildOn(context) else const SliverToBoxAdapter(child: _Off()),
                SliverToBoxAdapter(child: SizedBox(height: padding.bottom + 32)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildOn(BuildContext context) {
    final contents = SmartContents.watch(context);
    return [
      SliverToBoxAdapter(child: _Summary(contents: contents)),
      for (final row in contents.rows)
        SliverToBoxAdapter(
          key: ValueKey(row.series.id),
          child: _Series(row: row),
        ),
      const SliverToBoxAdapter(child: _LeftOut()),
      const SliverToBoxAdapter(child: _Choices()),
    ];
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.isOn});

  final bool isOn;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Row(
      children: [
        GlassButton(
          onPressed: () => unawaited(Navigator.of(context).maybePop()),
          size: 44,
          round: true,
          tooltip: t.common.back,
          child: const AppIcon(Symbols.arrow_back_rounded, fill: 1),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            isOn ? t.smartDownloads.title : '',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: tk.text,
              fontSize: 22,
              height: 1.15,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
            ),
          ),
        ),
        if (isOn)
          Semantics(
            label: t.smartDownloads.title,
            child: Switch(value: true, onChanged: (_) => unawaited(context.read<SmartDownloads>().turnOff())),
          ),
      ],
    );
  }
}

/// What there is to watch without internet, and the space it takes.
class _Summary extends StatelessWidget {
  const _Summary({required this.contents});

  final SmartContents contents;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final smart = context.watch<SmartDownloads>();
    final limit = smart.limitInGigabytes;
    final used = ByteFormatter.formatBytes(contents.bytes, decimals: 1);
    final note = _noteOf(smart, contents);
    final (head, under) = contents.textFor(smart);
    return Padding(
      padding: const EdgeInsets.fromLTRB(SmartDownloadsScreen._edge, 30, SmartDownloadsScreen._edge, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            head,
            style: TextStyle(
              color: tk.text,
              fontSize: 28,
              height: 1.15,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.8,
            ),
          ),
          if (under != null) ...[
            const SizedBox(height: 5),
            Text(under, style: TextStyle(color: tk.textMuted, fontSize: 16, height: 1.4)),
          ],
          if (!contents.isEmpty) ...[
            const SizedBox(height: 20),
            SpaceLine(episodes: contents.episodes.toList(), limit: smartLimitOf(smart), height: 8),
            const SizedBox(height: 8),
            Text(
              limit == null ? used : t.smartDownloads.used(used: used, limit: _sizeText(limit)),
              style: TextStyle(color: tk.textMuted, fontSize: 13),
            ),
          ],
          if (note != null) ...[
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppIcon(
                  switch (smart.hold) {
                    SmartHold.wifi => Symbols.wifi_rounded,
                    SmartHold.server => Symbols.cloud_off_rounded,
                    _ => Symbols.hard_drive_rounded,
                  },
                  size: 18,
                  color: tk.textMuted,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(note, style: TextStyle(color: tk.textMuted, fontSize: 14, height: 1.35)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Series extends StatelessWidget {
  const _Series({required this.row});

  final SmartRow row;

  Future<void> _ask(BuildContext context) async {
    final smart = context.read<SmartDownloads>();
    final box = context.findRenderObject()! as RenderBox;
    final leaveOut = await showAppMenu<bool>(
      context,
      anchorRect: box.localToGlobal(Offset.zero) & box.size,
      anchorAlignment: AppMenuAnchorAlignment.end,
      entries: [AppMenuItem(value: true, icon: Symbols.do_not_disturb_on_rounded, label: t.smartDownloads.leaveOut)],
    );
    if (leaveOut ?? false) await smart.leaveOut(row.series);
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final width = (MediaQuery.sizeOf(context).width * 0.52).clamp(180.0, 260.0);
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: SmartDownloadsScreen._edge, end: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    row.series.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: tk.text, fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: -0.3),
                  ),
                ),
                Builder(
                  builder: (context) => IconButton(
                    onPressed: () => unawaited(_ask(context)),
                    tooltip: t.downloads.options,
                    icon: AppIcon(Symbols.more_vert_rounded, size: 22, color: tk.textMuted),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: SmartEpisodeTile.heightFor(context, width),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: SmartDownloadsScreen._edge),
              itemCount: row.episodes.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, index) => SmartEpisodeTile(
                key: ValueKey(row.episodes[index].item.globalKey),
                episode: row.episodes[index],
                width: width,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The series someone took out, each with the way back.
class _LeftOut extends StatelessWidget {
  const _LeftOut();

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final smart = context.watch<SmartDownloads>();
    if (smart.leftOut.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: SettingsGroup(
        title: t.smartDownloads.leftOut,
        children: [
          for (final MapEntry(key: id, value: title) in smart.leftOut.entries)
            FocusableListTile(
              title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: Text(
                t.smartDownloads.takeIn,
                style: TextStyle(color: tk.text, fontSize: 13, fontWeight: FontWeight.w600),
              ),
              onTap: () => unawaited(smart.takeIn(id)),
            ),
        ],
      ),
    );
  }
}

class _Choices extends StatelessWidget {
  const _Choices();

  @override
  Widget build(BuildContext context) {
    final smart = context.watch<SmartDownloads>();
    return Padding(
      padding: const EdgeInsets.only(top: 28),
      child: ValueListenableBuilder(
        valueListenable: SettingsService.instance.listenable(SettingsService.downloadOnWifiOnly),
        builder: (context, wifiOnly, _) => SettingsGroup(
          children: [
            SegmentedSetting<int>(
              icon: Symbols.stacks_rounded,
              title: t.smartDownloads.perSeries,
              segments: [
                for (final count in SmartDownloads.perSeriesChoices) ButtonSegment(value: count, label: Text('$count')),
              ],
              selected: smart.perSeries,
              onChanged: (count) => unawaited(smart.setPerSeries(count)),
            ),
            SegmentedSetting<int?>(
              icon: Symbols.hard_drive_rounded,
              title: t.smartDownloads.space,
              segments: [
                for (final gigabytes in SmartDownloads.limitChoices)
                  ButtonSegment(
                    value: gigabytes,
                    label: gigabytes == null
                        ? AppIcon(Symbols.all_inclusive_rounded, size: 18, semanticLabel: t.smartDownloads.noLimit)
                        : Text(_sizeText(gigabytes)),
                  ),
              ],
              selected: smart.limitInGigabytes,
              onChanged: (gigabytes) => unawaited(smart.setLimit(gigabytes)),
            ),
            // Where no download may use it, there is nothing to choose.
            if (!wifiOnly)
              FocusableSwitchListTile(
                secondary: const AppIcon(Symbols.signal_cellular_alt_rounded, fill: 1),
                title: Text(t.smartDownloads.mobileData),
                subtitle: Text(t.smartDownloads.mobileDataHint),
                value: smart.mobileData,
                onChanged: (allowed) => unawaited(smart.setMobileData(allowed)),
              ),
          ],
        ),
      ),
    );
  }
}

/// What it would do, and the button for it.
class _Off extends StatelessWidget {
  const _Off();

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final smart = context.watch<SmartDownloads>();
    final left = smart.held.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(SmartDownloadsScreen._edge, 28, 0, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EpisodeBelt(
            titles: seriesPicturesOf(context),
            clientFor: (item) => smartClientOf(context, item),
            visible: 2.3,
          ),
          Padding(
            padding: const EdgeInsets.only(right: SmartDownloadsScreen._edge),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 30),
                Text(
                  t.smartDownloads.invite,
                  style: TextStyle(
                    color: tk.text,
                    fontSize: 30,
                    height: 1.12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.9,
                  ),
                ),
                const SizedBox(height: 26),
                _Point(
                  icon: Symbols.wifi_rounded,
                  title: t.smartDownloads.pointArrive,
                  text: t.smartDownloads.pointArriveHint,
                ),
                _Point(
                  icon: Symbols.check_rounded,
                  title: t.smartDownloads.pointLeave,
                  text: t.smartDownloads.pointLeaveHint,
                ),
                _Point(
                  icon: Symbols.bookmark_rounded,
                  title: t.smartDownloads.pointYours,
                  text: t.smartDownloads.pointYoursHint,
                ),
                const SizedBox(height: 14),
                AuroraButton(
                  expand: true,
                  onPressed: () => unawaited(smart.turnOn()),
                  child: Text(t.smartDownloads.turnOn),
                ),
                if (left > 0) ...[
                  const SizedBox(height: 22),
                  _StillHere(count: left, bytes: SmartContents.of(smart, context.watch<DownloadProvider>()).bytes),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Point extends StatelessWidget {
  const _Point({required this.icon, required this.title, required this.text});

  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: AppIcon(icon, size: 22, color: tk.text),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(color: tk.text, fontSize: 16, height: 1.3, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(text, style: TextStyle(color: tk.textMuted, fontSize: 14, height: 1.4)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// What they brought before they were turned off.
class _StillHere extends StatelessWidget {
  const _StillHere({required this.count, required this.bytes});

  final int count;
  final int bytes;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            t.smartDownloads.stillHere(n: count, size: ByteFormatter.formatBytes(bytes, decimals: 1)),
            style: TextStyle(color: tk.textMuted, fontSize: 14, height: 1.35),
          ),
        ),
        const SizedBox(width: 12),
        GlassButton(
          size: 38,
          onPressed: () => unawaited(context.read<SmartDownloads>().clear()),
          child: Text(t.smartDownloads.deleteAll),
        ),
      ],
    );
  }
}
