import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../i18n/app_locale_utils.dart';
import '../../i18n/strings.g.dart';
import '../../theme/aurora.dart';
import '../../theme/mono_tokens.dart';
import '../../utils/formatters.dart';
import 'people_screen.dart';

/// Hours watched in each of the last twelve months. The fullest one carries
/// its hours; the others tell them under the mouse or a finger.
class PersonMonths extends StatelessWidget {
  const PersonMonths({super.key, required this.months});

  final List<({DateTime month, Duration watched})> months;

  static const double _height = 128;

  @override
  Widget build(BuildContext context) {
    final tk = tokens(context);
    final locale = LocaleSettings.currentLocale.intlLocaleName;
    final short = MediaQuery.sizeOf(context).width < 900 ? DateFormat('LLLLL', locale) : DateFormat.MMM(locale);
    final most = months.fold(1, (most, month) => math.max(most, month.watched.inSeconds));
    final fullest = months.indexWhere((month) => month.watched.inSeconds == most);
    String hours(Duration time) => time < const Duration(hours: 1)
        ? formatDurationTextual(time.inMinutes * Duration.millisecondsPerMinute)
        : formatHours(time);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PeopleHeading(t.people.months),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final (i, month) in months.indexed)
              Expanded(
                child: Tooltip(
                  message: '${DateFormat.yMMMM(locale).format(month.month)}: ${hours(month.watched)}',
                  triggerMode: TooltipTriggerMode.tap,
                  child: Semantics(
                    label: '${DateFormat.yMMMM(locale).format(month.month)}: ${hours(month.watched)}',
                    excludeSemantics: true,
                    child: Column(
                      children: [
                        SizedBox(
                          height: 20,
                          child: i == fullest
                              // Wider than its bar: kept inside the page at both ends.
                              ? OverflowBox(
                                  maxWidth: 120,
                                  alignment: Alignment(months.length < 2 ? 0 : 2 * i / (months.length - 1) - 1, 0),
                                  child: Text(
                                    hours(month.watched),
                                    maxLines: 1,
                                    style: TextStyle(color: tk.text, fontSize: 12.5, fontWeight: FontWeight.w600),
                                  ),
                                )
                              : null,
                        ),
                        SizedBox(
                          height: _height,
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: Container(
                              width: 22,
                              margin: const EdgeInsets.symmetric(horizontal: 2),
                              height: math.max(2, _height * month.watched.inSeconds / most),
                              decoration: BoxDecoration(
                                color: i == fullest ? null : tk.text.withValues(alpha: 0.18),
                                gradient: i == fullest
                                    ? LinearGradient(
                                        begin: Alignment.bottomCenter,
                                        end: Alignment.topCenter,
                                        colors: tk.auroraLine.colors,
                                      )
                                    : null,
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          short.format(month.month),
                          maxLines: 1,
                          style: TextStyle(
                            color: i == fullest ? tk.text : tk.textMuted,
                            fontSize: 12.5,
                            fontWeight: i == fullest ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
