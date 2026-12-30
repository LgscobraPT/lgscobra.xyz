import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../i18n/app_locale_utils.dart';
import '../../../i18n/server_names.dart';
import '../../../i18n/strings.g.dart';
import '../../../people/people.dart';
import '../../../profiles/profile_avatar.dart';
import '../../../theme/mono_tokens.dart';
import 'person_light.dart';
import 'reveal.dart';
import 'rolling_number.dart';

/// Two people's taste: their faces slide over each other as far as they are
/// alike, and light up where they meet.
class PersonPair extends StatelessWidget {
  const PersonPair({super.key, required this.person, required this.me, required this.profile, required this.tone});

  final Person person;
  final Person me;
  final PersonProfile profile;
  final LightTone tone;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final alike = profile.alike;
    final both = [
      if (profile.sharedFilms > 0) t.people.filmCount(n: profile.sharedFilms),
      if (profile.sharedSeries > 0) t.people.seriesCount(n: profile.sharedSeries),
    ];
    return Reveal(
      duration: const Duration(milliseconds: 1500),
      builder: (context, shown) => LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 640;
          final faces = _Faces(
            person: person,
            me: me,
            size: narrow ? 118 : 168,
            alike: (alike ?? 0) / 100,
            tone: tone,
            shown: shown,
          );
          final words = Rise(
            shown: shown,
            from: 0.3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (alike != null)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      RollingNumber(
                        '$alike%',
                        shown: shown,
                        style: TextStyle(
                          color: tk.text,
                          fontSize: narrow ? 52 : 76,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -1,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Padding(
                          padding: EdgeInsets.only(bottom: narrow ? 9 : 14),
                          child: Text(
                            t.people.alike,
                            style: TextStyle(color: tk.text, fontSize: narrow ? 19 : 25, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 6),
                if (profile.commonGenres.isNotEmpty && alike != null)
                  Text(
                    t.people.bothLike(genres: joinWords(profile.commonGenres.map(serverNameInAppLanguage).toList())),
                    style: TextStyle(color: tk.text.withValues(alpha: 0.86), fontSize: 16.5, height: 1.4),
                  ),
                if (both.isNotEmpty)
                  Text(
                    t.people.inCommon(what: joinWords(both)),
                    style: TextStyle(color: tk.text.withValues(alpha: 0.62), fontSize: 15, height: 1.5),
                  ),
              ],
            ),
          );
          return narrow
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [faces, const SizedBox(height: 18), words],
                )
              : Row(
                  children: [
                    faces,
                    const SizedBox(width: 44),
                    Flexible(child: words),
                  ],
                );
        },
      ),
    );
  }
}

/// "a, b and c" in the language of the app.
String joinWords(List<String> words) => switch (words.length) {
  0 => '',
  1 => words.single,
  _ => t.people.and(
    list: words.sublist(0, words.length - 1).join(LocaleSettings.currentLocale.listComma),
    last: words.last,
  ),
};

extension on AppLocale {
  String get listComma => switch (intlLocaleName.split('_').first) {
    'zh' || 'ja' => '、',
    _ => ', ',
  };
}

class _Faces extends StatelessWidget {
  const _Faces({
    required this.person,
    required this.me,
    required this.size,
    required this.alike,
    required this.tone,
    required this.shown,
  });

  final Person person;
  final Person me;
  final double size;

  /// From 0 to 1.
  final double alike;
  final LightTone tone;
  final Animation<double> shown;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    // Faces stay recognisable: they never cover each other by more than half.
    final overlap = alike * 0.52;
    final apart = size * (1.12 - overlap - 0.12 * alike.sign);
    return SizedBox(
      width: size * 2.12,
      height: size,
      child: AnimatedBuilder(
        animation: shown,
        builder: (context, _) {
          final come = part(shown.value, 0, 0.75, Curves.easeOutBack);
          final distance = size * 1.12 + (apart - size * 1.12) * come;
          final middle = size * 1.06;
          Widget face(Person who, Color rim) => Container(
            width: size,
            height: size,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(shape: BoxShape.circle, color: rim),
            child: ProfileAvatar(profile: who.asProfile, size: size - 8, showLockBadge: false),
          );
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(left: middle - distance / 2 - size / 2, child: face(me, tk.text.withValues(alpha: 0.9))),
              Positioned(left: middle + distance / 2 - size / 2, child: face(person, tone.mark)),
              if (alike > 0)
                Positioned.fill(
                  child: CustomPaint(
                    painter: _MeetPainter(
                      distance: distance,
                      size: size,
                      light: tone.mark,
                      strength: part(shown.value, 0.55, 1),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// The light where two circles cover each other.
class _MeetPainter extends CustomPainter {
  const _MeetPainter({required this.distance, required this.size, required this.light, required this.strength});

  final double distance;
  final double size;
  final Color light;
  final double strength;

  @override
  void paint(Canvas canvas, Size box) {
    if (distance >= size || strength <= 0) return;
    final middle = box.center(Offset.zero);
    Path circle(double x) => Path()..addOval(Rect.fromCircle(center: middle.translate(x, 0), radius: size / 2));
    final lens = Path.combine(PathOperation.intersect, circle(-distance / 2), circle(distance / 2));
    canvas
      ..drawPath(
        lens,
        Paint()
          ..color = light.withValues(alpha: 0.55 * strength)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(1, size * 0.09)),
      )
      ..drawPath(
        lens,
        Paint()
          ..blendMode = BlendMode.screen
          ..color = light.withValues(alpha: 0.5 * strength),
      )
      ..drawPath(
        lens,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white.withValues(alpha: 0.75 * strength),
      );
  }

  @override
  bool shouldRepaint(_MeetPainter old) =>
      old.distance != distance || old.strength != strength || old.light != light || old.size != size;
}
