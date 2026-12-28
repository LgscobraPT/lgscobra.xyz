import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../i18n/strings.g.dart';
import '../../profiles/viewer_history.dart';
import '../../services/base_shared_preferences_service.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/platform_detector.dart';
import '../../widgets/app_icon.dart';
import 'year_review_screen.dart';

/// The year to invite to around New Year, from mid December to the end of
/// January; null for the rest of the year.
int? yearToInviteTo(DateTime now) {
  if (now.month == 12 && now.day >= 15) return now.year;
  return now.month == 1 ? now.year - 1 : null;
}

/// Offers a profile its year in review on the home page, until it is opened
/// or closed.
class YearReviewInvite extends StatefulWidget {
  const YearReviewInvite({super.key, required this.profileId, this.now});

  final String? profileId;
  final DateTime? now;

  @override
  State<YearReviewInvite> createState() => _YearReviewInviteState();
}

class _YearReviewInviteState extends State<YearReviewInvite> {
  SharedPreferencesWithCache? _prefs;

  String get _answeredKey => 'year_review_answered_${widget.profileId}';

  @override
  void initState() {
    super.initState();
    unawaited(_attach());
  }

  Future<void> _attach() async {
    final prefs = await BaseSharedPreferencesService.sharedCache();
    if (mounted) setState(() => _prefs = prefs);
  }

  void _answer(int year) {
    unawaited(_prefs?.setInt(_answeredKey, year));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final year = yearToInviteTo(widget.now ?? DateTime.now());
    final prefs = _prefs;
    if (year == null || prefs == null || widget.profileId == null) return const SizedBox.shrink();
    if ((prefs.getInt(_answeredKey) ?? 0) >= year) return const SizedBox.shrink();
    // A profile that has watched nothing has nothing to look back on.
    if (ViewerHistory.active?.entries.isEmpty ?? false) return const SizedBox.shrink();

    final tk = tokens(context);
    final compact = MediaQuery.sizeOf(context).width < 600;
    void open() {
      _answer(year);
      unawaited(openYearReview(context));
    }

    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          t.yearReview.ready(year: year),
          style: TextStyle(
            fontSize: compact ? 20 : 26,
            height: 1.2,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: tk.onAurora,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          t.yearReview.readyHint,
          style: TextStyle(fontSize: 14.5, height: 1.4, color: tk.onAurora.withValues(alpha: 0.82)),
        ),
      ],
    );
    final button = FilledButton(
      style: FilledButton.styleFrom(backgroundColor: tk.onAurora, foregroundColor: tk.auroraColors.first),
      onPressed: open,
      child: Text(t.yearReview.open),
    );
    final close = IconButton(
      tooltip: t.common.close,
      onPressed: () => _answer(year),
      icon: AppIcon(Symbols.close_rounded, color: tk.onAurora),
    );
    final edge = PlatformDetector.usesTopNavigation(context) ? PlatformDetector.desktopPageGutter : 16.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(edge, 8, edge, 24),
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: tk.aurora, borderRadius: BorderRadius.circular(tk.radiusLg)),
        child: Padding(
          padding: EdgeInsets.fromLTRB(compact ? 20 : 28, compact ? 14 : 20, 10, compact ? 18 : 20),
          child: compact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Padding(padding: const EdgeInsets.only(top: 6), child: text),
                        ),
                        close,
                      ],
                    ),
                    const SizedBox(height: 14),
                    button,
                  ],
                )
              : Row(
                  children: [
                    Expanded(child: text),
                    const SizedBox(width: 20),
                    button,
                    const SizedBox(width: 6),
                    close,
                  ],
                ),
        ),
      ),
    );
  }
}
