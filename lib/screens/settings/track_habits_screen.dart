import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../services/settings_service.dart';
import '../../theme/mono_tokens.dart';
import '../../tracks/track_habits.dart';
import '../../tracks/track_learning.dart';
import '../../tracks/track_taste.dart';
import '../../tracks/track_words.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/growing_card.dart';
import '../../widgets/overlay_sheet.dart';
import '../../widgets/setting_tile.dart';
import '../../widgets/settings_builder.dart';
import '../../widgets/settings_page.dart';
import '../../widgets/settings_section.dart';
import '../../widgets/video_controls/sheets/player_card_page.dart';
import '../../widgets/video_controls/sheets/player_card_parts.dart';

/// Which languages each kind of title starts in, what that was learned from,
/// and a way to settle or forget it.
class TrackHabitsScreen extends StatefulWidget {
  const TrackHabitsScreen({super.key});

  @override
  State<TrackHabitsScreen> createState() => _TrackHabitsScreenState();
}

class _TrackHabitsScreenState extends State<TrackHabitsScreen> {
  @override
  void initState() {
    super.initState();
    // What was chosen on another device meanwhile.
    unawaited(context.read<TrackHabits>().sync());
  }

  @override
  Widget build(BuildContext context) {
    return OverlaySheetHost(
      canPop: true,
      child: SettingsPage(
        title: Text(t.trackHabits.title),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
            child: Text(
              t.trackHabits.intro,
              style: TextStyle(fontSize: 15, height: 1.45, color: tokens(context).textMuted),
            ),
          ),
          SettingsBuilder(
            prefs: const [
              SettingsService.learnTrackHabits,
              SettingsService.rememberTrackSelections,
              SettingsService.followServerTrackSelections,
            ],
            builder: (context) => _Kinds(isOn: context.read<TrackHabits>().isOn),
          ),
          const SizedBox(height: 24),
          SettingsBuilder(
            prefs: const [SettingsService.rememberTrackSelections, SettingsService.followServerTrackSelections],
            builder: (context) => SettingsGroup(
              children: [
                SettingSwitchTile(
                  pref: SettingsService.learnTrackHabits,
                  icon: Symbols.record_voice_over_rounded,
                  title: t.trackHabits.learn,
                  subtitle: _heldBack ?? t.trackHabits.learnDescription,
                ),
              ],
            ),
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  /// Why nothing starts by habit although it is switched on.
  String? get _heldBack {
    final settings = SettingsService.instance;
    return !settings.read(SettingsService.rememberTrackSelections)
        ? t.trackHabits.needs(setting: t.settings.rememberTrackSelections)
        : settings.read(SettingsService.followServerTrackSelections)
        ? t.trackHabits.waitsFor(setting: t.settings.followServerTrackSelections)
        : null;
  }
}

/// A card for each kind of title, as many beside each other as fit.
class _Kinds extends StatelessWidget {
  const _Kinds({required this.isOn});

  final bool isOn;

  static const double _gap = 12;
  static const double _narrowest = 300;
  static const double _roomy = 420;

  @override
  Widget build(BuildContext context) {
    final habits = context.watch<TrackHabits>();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Never three and one left over.
          final beside = constraints.maxWidth >= 4 * _roomy
              ? 4
              : constraints.maxWidth >= 2 * _narrowest
              ? 2
              : 1;
          final width = (constraints.maxWidth - _gap * (beside - 1)) / beside;
          return AnimatedOpacity(
            opacity: isOn ? 1 : 0.4,
            duration: tokens(context).normal,
            child: Wrap(
              spacing: _gap,
              runSpacing: _gap,
              children: [
                for (final kind in TitleKind.values)
                  SizedBox(
                    width: width,
                    child: _KindCard(
                      kind: kind,
                      habit: habits.of(kind),
                      enabled: isOn,
                      followsOthers:
                          kind == TitleKind.animation &&
                          !(habits.of(TitleKind.movie).isEmpty && habits.of(TitleKind.series).isEmpty),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _KindCard extends StatelessWidget {
  const _KindCard({required this.kind, required this.habit, required this.enabled, required this.followsOthers});

  final TitleKind kind;
  final KindHabit habit;
  final bool enabled;

  /// Whether it starts like films and series do while nothing is known of it.
  final bool followsOthers;

  static const double _radius = 24;

  static IconData _iconOf(TitleKind kind) => switch (kind) {
    TitleKind.anime => Symbols.ramen_dining_rounded,
    TitleKind.animation => Symbols.animation_rounded,
    TitleKind.movie => Symbols.movie_rounded,
    TitleKind.series => Symbols.live_tv_rounded,
  };

  void _open(BuildContext context) {
    final habits = context.read<TrackHabits>();
    unawaited(
      OverlaySheetController.of(context).show<void>(
        card: SheetCard(from: context, width: 600),
        builder: (_) => ListenableBuilder(
          listenable: habits,
          builder: (_, _) => _KindChoices(kind: kind, habits: habits),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final audio = habit.audio;
    final subtitle = habit.subtitle;
    final source = habitSource(habit);
    final heading = audio?.asSound ?? (habit.isEmpty ? t.trackHabits.nothing : t.trackHabits.audioUnknown);
    final below = habit.isEmpty
        ? (followsOthers ? t.trackHabits.nothingAnimation : t.trackHabits.nothingHint)
        : subtitle?.asSubtitles ?? t.trackHabits.subtitlesUnknown;
    final own = audio == null ? null : ownNameOf(audio.language);
    return CardPressable(
      label: kind.words,
      value: [heading, below, ?source].join(', '),
      radius: _radius,
      onTap: enabled ? () => _open(context) : null,
      builder: (context, lit) => AnimatedContainer(
        duration: tk.normal,
        height: 190,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(_radius),
          gradient: LinearGradient(
            begin: AlignmentDirectional.bottomStart,
            end: AlignmentDirectional.topEnd,
            colors: [
              tk.surface,
              Color.alphaBlend(tk.accent.withValues(alpha: habit.isEmpty ? 0.02 : (lit ? 0.20 : 0.11)), tk.surface),
            ],
          ),
          border: Border.all(color: lit ? tk.accent.withValues(alpha: 0.45) : tk.text.withValues(alpha: 0.07)),
        ),
        child: Stack(
          children: [
            if (own != null)
              // Beside the kind and above what the card says, whatever the size.
              PositionedDirectional(
                end: 18,
                top: 6,
                height: 104,
                start: 150,
                child: ExcludeSemantics(
                  child: _Turning(
                    id: own,
                    alignment: AlignmentDirectional.topEnd,
                    child: AnimatedScale(
                      scale: lit ? 1.06 : 1,
                      alignment: AlignmentDirectional.topEnd.resolve(Directionality.of(context)),
                      duration: tk.expressive,
                      curve: Curves.easeOutCubic,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.topEnd,
                        child: Text(
                          own,
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                            fontSize: 82,
                            height: 1.2,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1,
                            color: tk.accent.withValues(alpha: lit ? 0.26 : 0.15),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      LivelyIcon(_iconOf(kind), lit: lit, turn: 0, size: 20, color: tk.accent),
                      const SizedBox(width: 10),
                      Text(
                        kind.words,
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: tk.text),
                      ),
                    ],
                  ),
                  const Spacer(),
                  _Turning(
                    id: heading,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        heading,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: habit.isEmpty ? 22 : 30,
                          height: 1.15,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.5,
                          color: habit.isEmpty ? tk.textMuted : tk.text,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  _Turning(
                    id: below,
                    child: Text(
                      below,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: habit.isEmpty ? 13 : 15,
                        height: 1.3,
                        fontWeight: habit.isEmpty ? FontWeight.w400 : FontWeight.w600,
                        color: habit.isEmpty ? tk.textMuted : tk.text.withValues(alpha: 0.86),
                      ),
                    ),
                  ),
                  if (source != null) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        AppIcon(
                          habit.isSettled ? Symbols.push_pin_rounded : Symbols.auto_awesome_rounded,
                          size: 15,
                          color: tk.textMuted,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            source,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, height: 1.3, color: tk.textMuted),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lets new words take the place of the old.
class _Turning extends StatelessWidget {
  const _Turning({required this.id, required this.child, this.alignment = AlignmentDirectional.centerStart});

  final Object id;
  final AlignmentGeometry alignment;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 320),
    switchInCurve: Curves.easeOutCubic,
    switchOutCurve: Curves.easeInCubic,
    layoutBuilder: (current, before) => Stack(alignment: alignment, children: [...before, ?current]),
    transitionBuilder: (child, shown) => FadeTransition(
      opacity: shown,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.35), end: Offset.zero).animate(shown),
        child: child,
      ),
    ),
    child: KeyedSubtree(key: ValueKey(id), child: child),
  );
}

/// The languages to settle a kind on, and the way back to what was learned.
class _KindChoices extends StatelessWidget {
  const _KindChoices({required this.kind, required this.habits});

  final TitleKind kind;
  final TrackHabits habits;

  /// What films and series are mostly dubbed and subtitled in. The languages
  /// someone really picks come before these.
  static const _common = [
    TrackTaste('en'),
    TrackTaste('pt'),
    TrackTaste('pt', region: 'PT'),
    TrackTaste('pt', region: 'BR'),
    TrackTaste('ja'),
    TrackTaste('es'),
    TrackTaste('fr'),
    TrackTaste('de'),
    TrackTaste('it'),
    TrackTaste('ko'),
    TrackTaste('zh'),
  ];

  static List<TrackTaste> _languages(Iterable<TrackTaste> chosen, TrackTaste? settled) {
    final languages = <TrackTaste>[];
    for (final taste in [...chosen, ..._common, ?settled]) {
      if (taste.isOff || taste.isOriginal || taste.isSigns) continue;
      if (!languages.any((other) => _isSame(other, taste))) {
        languages.add(TrackTaste(taste.language, region: taste.region));
      }
    }
    return languages;
  }

  @override
  Widget build(BuildContext context) {
    final habit = habits.of(kind);
    final rule = habit.rule;
    final learnedSubtitle = habit.learnedSubtitle;
    final nothingYet = habit.isEmpty && !habit.isSettled;
    return PlayerCardPage(
      title: kind.words,
      footer: nothingYet
          ? null
          : Padding(
              padding: const EdgeInsets.fromLTRB(playerCardPadding, 0, playerCardPadding, playerCardPadding),
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                heightFactor: 1,
                child: PlayerCardLink(
                  label: t.trackHabits.forget,
                  icon: Symbols.restart_alt_rounded,
                  onTap: () {
                    habits.forgetKind(kind);
                    OverlaySheetController.of(context).close();
                  },
                ),
              ),
            ),
      child: PlayerCardPair(
        startLabel: t.videoControls.audioLabel,
        endLabel: t.videoControls.subtitlesLabel,
        start: _Options(
          selected: rule?.audio,
          asPicked: habit.learnedAudio?.asSound,
          options: [TrackTaste.original, ..._languages(habits.heard, rule?.audio)],
          words: (taste) => taste.asSound,
          onChanged: (taste) => habits.settleAudio(kind, taste),
        ),
        end: _Options(
          selected: rule?.subtitle,
          asPicked: learnedSubtitle == null
              ? null
              : learnedSubtitle.isOff || learnedSubtitle.isSigns
              ? learnedSubtitle.asSubtitles
              : learnedSubtitle.asSound,
          options: [TrackTaste.off, TrackTaste.onlySigns, ..._languages(habits.read, rule?.subtitle)],
          words: (taste) => taste.isOff || taste.isSigns ? taste.asSubtitles : taste.asSound,
          onChanged: (taste) => habits.settleSubtitle(kind, taste),
        ),
      ),
    );
  }
}

/// Whether both read the same in the list.
bool _isSame(TrackTaste a, TrackTaste b) => a.isLike(b) && (a.isSigns || a.region == b.region);

class _Options extends StatelessWidget {
  const _Options({
    required this.selected,
    required this.asPicked,
    required this.options,
    required this.words,
    required this.onChanged,
  });

  /// Null for what was learned.
  final TrackTaste? selected;

  /// What was learned, in words.
  final String? asPicked;
  final List<TrackTaste> options;
  final String Function(TrackTaste taste) words;
  final ValueChanged<TrackTaste?> onChanged;

  @override
  Widget build(BuildContext context) {
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
      children: [
        PlayerCardOption(
          label: t.trackHabits.asPicked,
          detail: asPicked ?? t.trackHabits.nothing,
          selected: selected == null,
          onTap: () => onChanged(null),
        ),
        for (final taste in options)
          PlayerCardOption(
            label: words(taste),
            selected: selected != null && _isSame(selected!, taste),
            onTap: () => onChanged(taste),
          ),
      ],
    );
  }
}
