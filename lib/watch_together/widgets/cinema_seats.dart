import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:openwatchparty/openwatchparty.dart' as owp;
import 'package:provider/provider.dart';

import '../../focus/focusable_wrapper.dart';
import '../../i18n/strings.g.dart';
import '../../profiles/active_profile_provider.dart';
import '../../profiles/profile_avatar.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/initials_palette.dart';
import '../../widgets/app_icon.dart';
import '../providers/watch_together_provider.dart';
import 'watch_labels.dart';
import 'watch_room_sections.dart';

/// Everyone in the room, seen from behind in the seats before the screen.
/// The host opens what they can do with someone from their seat; a free seat
/// hands out an invite.
class CinemaSeats extends StatelessWidget {
  const CinemaSeats({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<WatchTogetherProvider>();
    final people = provider.participants;
    final code = provider.formattedRoomCode;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final compact = width < 560;
        final seatWidth = compact
            ? 64.0
            : width < 1000
            ? 122.0
            : 148.0;
        final perRow = (width / seatWidth).floor().clamp(2, 8);
        final wanted = math.max(people.length + (provider.isLocked ? 0 : 1), math.min(perRow, 5));
        final tiny = width < 440;
        final rows = (wanted / perRow).ceil();
        // The last row is filled up, so that the rows stay whole.
        final seats = rows == 1 ? wanted : rows * perRow;
        final each = math.min(rows == 1 ? seats : perRow, perRow);
        final metrics = tiny
            ? _SeatMetrics.tiny
            : compact
            ? _SeatMetrics.small
            : width < 1000
            ? _SeatMetrics.medium
            : _SeatMetrics.large;
        return CustomPaint(
          painter: _ScreenLight(tokens(context).auroraLight),
          child: Padding(
            padding: EdgeInsets.only(top: compact ? 18 : 30),
            child: Column(
              children: [
                for (var row = 0; row < rows; row++)
                  Padding(
                    padding: EdgeInsets.only(bottom: row == rows - 1 ? 0 : 10),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = 0; i < each; i++)
                          Flexible(
                            child: Padding(
                              // A row of seats bends around the screen.
                              padding: EdgeInsets.only(top: _bend(i, each) * metrics.bend),
                              child: SizedBox(
                                // A phone shares its whole width out.
                                width: compact ? width / each : seatWidth,
                                child: switch (row * perRow + i) {
                                  final seat when seat < people.length => CinemaSeat(
                                    key: ValueKey(people[seat].peerId),
                                    participant: people[seat],
                                    metrics: metrics,
                                  ),
                                  final seat => _FreeSeat(
                                    metrics: metrics,
                                    first: seat == people.length,
                                    onInvite: code == null || provider.isLocked
                                        ? null
                                        : () => unawaited(shareRoomInvite(context, code)),
                                  ),
                                },
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  static double _bend(int seat, int seats) {
    if (seats < 3) return 0;
    final fromMiddle = (seat - (seats - 1) / 2) / ((seats - 1) / 2);
    return (1 - fromMiddle * fromMiddle);
  }
}

/// How big a seat is drawn, by the room there is.
enum _SeatMetrics {
  tiny(head: 42, back: 44, name: 11.5, state: 10.5, bend: 7),
  small(head: 48, back: 46, name: 12, state: 10.5, bend: 7),
  medium(head: 62, back: 58, name: 13, state: 11.5, bend: 16),
  large(head: 76, back: 66, name: 14.5, state: 12.5, bend: 20);

  const _SeatMetrics({
    required this.head,
    required this.back,
    required this.name,
    required this.state,
    required this.bend,
  });

  final double head;
  final double back;
  final double name;
  final double state;

  /// How far the middle of a row stands back.
  final double bend;

  bool get narrow => this == tiny || this == small;
}

/// What the screen throws on the seats.
class _ScreenLight extends CustomPainter {
  const _ScreenLight(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final reach = Rect.fromLTWH(0, 0, size.width, size.height * 0.95);
    final beam = Path()
      ..moveTo(size.width * 0.10, -30)
      ..lineTo(size.width * 0.90, -30)
      ..lineTo(size.width * 0.98, reach.bottom)
      ..lineTo(size.width * 0.02, reach.bottom)
      ..close();
    canvas.clipRect(Offset.zero & size);
    canvas.drawPath(
      beam,
      Paint()
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22)
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: color.a * 0.38),
            color.withValues(alpha: 0),
          ],
        ).createShader(reach),
    );
  }

  @override
  bool shouldRepaint(_ScreenLight oldDelegate) => oldDelegate.color != color;
}

/// One participant: their picture over the back of a seat with their name,
/// and what their player is doing.
class CinemaSeat extends StatelessWidget {
  const CinemaSeat({super.key, required this.participant, this._metrics = _SeatMetrics.medium});

  final owp.Participant participant;
  final _SeatMetrics _metrics;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<WatchTogetherProvider>();
    final tk = tokens(context);
    final me = participant.peerId == provider.myPeerId;
    final canManage = provider.isHost && !me;
    final name = me ? t.watchTogether.nameYou(name: participant.name) : participant.name;
    final (state, color) = _state(provider, tk, Theme.of(context).colorScheme.error);
    // The narrowest seats keep the name whole; the picture says who it is.
    final shownName = _metrics == _SeatMetrics.tiny ? participant.name : name;
    final details = [
      watchClientApp(participant.client),
      state,
      if (participant.offsetMs != 0) t.watchTogether.participantOffset(offset: watchOffsetText(participant.offsetMs)),
    ].join(' · ');

    final seat = Tooltip(
      message: canManage ? '$details\n${t.watchTogether.seatActions}' : details,
      textAlign: TextAlign.center,
      child: _SeatShape(
        metrics: _metrics,
        head: Opacity(
          opacity: participant.connected ? 1 : 0.35,
          child: _Head(name: participant.name, me: me, host: participant.host, size: _metrics.head),
        ),
        back: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              shownName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: _metrics.name, height: 1.25, fontWeight: FontWeight.w700, color: tk.text),
            ),
            const SizedBox(height: 3),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: color),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    state,
                    maxLines: 1,
                    style: TextStyle(fontSize: _metrics.state, height: 1.25, color: tk.textMuted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (!canManage) return seat;
    void open() => unawaited(showWatchParticipantActions(context, participant.peerId));
    return FocusableWrapper(
      borderRadius: 18,
      descendantsAreFocusable: false,
      semanticLabel: '$name. $details',
      onSelect: open,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: open, child: seat),
      ),
    );
  }

  /// The one thing worth knowing about them now, and its colour.
  (String, Color) _state(WatchTogetherProvider provider, MonoTokens tk, Color error) {
    if (!participant.connected) return (t.watchTogether.disconnected, tk.textMuted);
    if (!provider.hasMedia) return (t.watchTogether.inRoom, activeBlue);
    final match = participant.match?.state;
    if (match == owp.MatchState.unavailable) return (t.watchTogether.noCopy, error);
    if (match == owp.MatchState.searching) return (watchMatchStateText(match!), tk.textMuted);
    return switch (participant.player) {
      owp.PlayerState.idle => (t.watchTogether.notWatching, tk.textMuted),
      owp.PlayerState.ready when provider.room?.phase == owp.Phase.playing => (t.watchTogether.watching, activeBlue),
      owp.PlayerState.ready => (watchPlayerStateText(participant.player), activeBlue),
      final player => (watchPlayerStateText(player), tk.textMuted),
    };
  }
}

class _FreeSeat extends StatefulWidget {
  const _FreeSeat({required this.metrics, required this.first, required this.onInvite});

  final _SeatMetrics metrics;

  /// The one that says what it is for.
  final bool first;
  final VoidCallback? onInvite;

  @override
  State<_FreeSeat> createState() => _FreeSeatState();
}

class _FreeSeatState extends State<_FreeSeat> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final headSize = widget.metrics.head;
    final invite = widget.onInvite;
    final lit = _hovered || widget.first;
    final seat = AnimatedOpacity(
      opacity: invite == null
          ? 0.28
          : lit
          ? 1
          : 0.45,
      duration: tk.fast,
      child: _SeatShape(
        metrics: widget.metrics,
        free: true,
        head: invite == null || !lit
            ? SizedBox(width: headSize, height: headSize)
            : Container(
                width: headSize,
                height: headSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: tk.text.withValues(alpha: _hovered ? 0.18 : 0.08),
                  border: Border.all(color: tk.text.withValues(alpha: 0.30)),
                ),
                child: AppIcon(Symbols.person_add_rounded, size: headSize * 0.39, fill: 1, color: tk.text),
              ),
        back: Text(
          invite != null && lit ? t.watchTogether.inviteSeat : '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: widget.metrics.name, fontWeight: FontWeight.w600, color: tk.textMuted),
        ),
      ),
    );
    if (invite == null) return ExcludeSemantics(child: seat);
    final button = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: invite, child: seat),
    );
    // One stop for a remote control is enough for a row that all does the same.
    if (!widget.first) return ExcludeSemantics(child: button);
    return FocusableWrapper(
      borderRadius: 18,
      descendantsAreFocusable: false,
      semanticLabel: t.watchTogether.shareInvite,
      onSelect: invite,
      child: button,
    );
  }
}

/// A head over the back of a seat, both seen from behind.
class _SeatShape extends StatelessWidget {
  const _SeatShape({required this.metrics, required this.head, required this.back, this.free = false});

  final _SeatMetrics metrics;
  final Widget head;
  final Widget back;
  final bool free;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: metrics.narrow ? 3 : 5, vertical: 6),
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          head,
          Container(
            margin: EdgeInsets.only(top: metrics.head * 0.80),
            height: metrics.back,
            width: double.infinity,
            alignment: Alignment.center,
            padding: EdgeInsets.symmetric(horizontal: metrics.narrow ? 4 : 8),
            decoration: BoxDecoration(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(20), bottom: Radius.circular(9)),
              border: Border.all(color: tk.text.withValues(alpha: free ? 0.12 : 0.16)),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  // Opaque: the picture ends where the seat begins.
                  Color.alphaBlend(tk.auroraColors[1].withValues(alpha: free ? 0.16 : 0.62), tk.surface),
                  Color.alphaBlend(tk.auroraColors[0].withValues(alpha: free ? 0.10 : 0.42), tk.bg),
                ],
              ),
            ),
            child: back,
          ),
        ],
      ),
    );
  }
}

class _Head extends StatelessWidget {
  const _Head({required this.name, required this.me, required this.host, required this.size});

  final String name;
  final bool me;
  final bool host;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final badge = size * 0.4;
    // Only their name travels with the others; this user's picture is here.
    final profiles = me ? context.watch<ActiveProfileProvider?>() : null;
    final profile = profiles?.active;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (profile != null)
            ProfileAvatar(
              profile: profile,
              size: size,
              showLockBadge: false,
              avatarUrl: profiles?.avatarUrlFor(profile.id),
            )
          else
            Container(
              alignment: const Alignment(0, -0.25),
              decoration: BoxDecoration(shape: BoxShape.circle, color: colorForName(name, Theme.of(context))),
              child: Text(
                initialOf(name),
                style: TextStyle(color: Colors.white, fontSize: size * 0.4, height: 1, fontWeight: FontWeight.w700),
              ),
            ),
          if (host)
            Positioned(
              top: -5,
              right: -5,
              child: Tooltip(
                message: t.watchTogether.hostBadge,
                child: Container(
                  key: const ValueKey('host'),
                  width: badge,
                  height: badge,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: tk.auroraMark,
                    border: Border.all(color: tk.bg, width: 2),
                  ),
                  child: AppIcon(Symbols.crown_rounded, fill: 1, size: badge * 0.56, color: tk.onAurora),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
