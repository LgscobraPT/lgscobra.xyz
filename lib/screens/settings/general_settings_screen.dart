import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../i18n/app_locale_utils.dart';
import '../../i18n/strings.g.dart';
import '../../navigation/navigation_tabs.dart';
import '../../opening/app_opening.dart';
import '../../opening/opening_mode.dart';
import '../../people/people_board.dart';
import '../../profiles/active_profile_provider.dart';
import '../../services/settings_service.dart';
import '../../utils/platform_detector.dart';
import '../people/public_profile_switch.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/focusable_list_tile.dart';
import '../../widgets/language_reveal.dart';
import '../../widgets/setting_tile.dart';
import '../../widgets/settings_page.dart';
import '../../widgets/settings_section.dart';
import '../../widgets/sign_in_posters_tile.dart';
import 'settings_utils.dart';

/// App-level preferences that are not about looks or playback: language,
/// what happens at startup, and desktop window behavior.
class GeneralSettingsScreen extends StatelessWidget {
  const GeneralSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    // Watched at build level so the tiles can be excluded with a plain `if` —
    // a child that renders SizedBox.shrink() would corrupt the group corners.
    final hasMultipleProfiles = context.watch<ActiveProfileProvider>().hasMultipleProfiles;
    return SettingsPage(
      title: Text(t.settings.general),
      children: [
        SettingsGroup(title: t.settings.languageAndRegion, children: [_languageSelector(context)]),

        SettingsGroup(
          title: t.settings.startup,
          children: [
            _startupSectionSelector(),
            SettingSelectionTile<OpeningMode>(
              pref: SettingsService.openingMode,
              icon: Symbols.bolt_rounded,
              title: t.opening.title,
              subtitleBuilder: _openingLabel,
              options: [for (final mode in OpeningMode.values) DialogOption(value: mode, title: _openingLabel(mode))],
            ),
            FocusableListTile(
              leading: const AppIcon(Symbols.play_circle_rounded, fill: 1),
              title: Text(t.opening.watch),
              onTap: () => AppOpening.replay(
                withSound: SettingsService.instance.read(SettingsService.openingMode) != OpeningMode.silent,
              ),
            ),
            if (hasMultipleProfiles)
              SettingSwitchTile(
                pref: SettingsService.requireProfileSelectionOnOpen,
                icon: Symbols.person_rounded,
                title: t.settings.requireProfileSelectionOnOpen,
                subtitle: t.settings.requireProfileSelectionOnOpenDescription,
              ),
            if (Platform.isAndroid || PlatformDetector.isDesktopOS())
              SettingSwitchTile(
                pref: SettingsService.forceTvMode,
                icon: Symbols.tv_rounded,
                title: t.settings.forceTvMode,
                subtitle: t.settings.forceTvModeDescription,
              ),
          ],
        ),

        SettingsGroup(
          title: t.alerts.notifications,
          children: [
            SettingSwitchTile(
              pref: SettingsService.episodeAlerts,
              icon: Symbols.notifications_rounded,
              title: t.alerts.setting,
              subtitle: t.alerts.settingDescription,
            ),
          ],
        ),

        if (context.watch<PeopleBoard?>()?.me != null)
          SettingsGroup(title: t.people.title, children: const [PublicProfileSwitch()]),

        if (administratorClient(context) != null)
          SettingsGroup(title: t.cinema.signInPage, children: const [SignInPostersTile()]),

        if (PlatformDetector.isDesktopOS())
          SettingsGroup(
            title: t.settings.window,
            children: [
              SettingSwitchTile(
                pref: SettingsService.startInFullscreen,
                icon: Symbols.fullscreen_rounded,
                title: t.settings.startInFullscreen,
                subtitle: t.settings.startInFullscreenDescription,
              ),
            ],
          ),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _languageSelector(BuildContext context) {
    return FocusableListTile(
      leading: const AppIcon(Symbols.language_rounded, fill: 1),
      title: Text(t.settings.language),
      subtitle: Text(_getLanguageDisplayName(LocaleSettings.currentLocale)),
      trailing: const AppIcon(Symbols.chevron_right_rounded, fill: 1),
      onTap: () async {
        final picked = await showSelectionDialog<AppLocale>(
          context: context,
          title: t.settings.language,
          options: languagePickerLocales
              .map((locale) => DialogOption(value: locale, title: _getLanguageDisplayName(locale)))
              .toList(),
          currentValue: LocaleSettings.currentLocale,
        );
        if (picked != null) {
          final value = picked.value;
          if (context.mounted) {
            await LanguageReveal.switchTo(context, value);
          }
        }
      },
    );
  }

  String _openingLabel(OpeningMode mode) => switch (mode) {
    OpeningMode.withSound => t.opening.withSound,
    OpeningMode.silent => t.opening.silent,
    OpeningMode.off => t.opening.off,
  };

  String _startupSectionLabel(NavigationTabId id) => allNavigationTabs.firstWhere((t) => t.id == id).getLabel();

  Widget _startupSectionSelector() => SettingSelectionTile<NavigationTabId>(
    pref: SettingsService.startupSection,
    icon: Symbols.start_rounded,
    title: t.settings.startupSection,
    subtitleBuilder: _startupSectionLabel,
    options: startupSectionTabs.map((id) => DialogOption(value: id, title: _startupSectionLabel(id))).toList(),
  );

  String _getLanguageDisplayName(AppLocale locale) {
    switch (locale) {
      case AppLocale.en:
        return 'English';
      case AppLocale.sv:
        return 'Svenska';
      case AppLocale.fr:
        return 'Français';
      case AppLocale.it:
        return 'Italiano';
      case AppLocale.nl:
        return 'Nederlands';
      case AppLocale.de:
        return 'Deutsch';
      case AppLocale.hu:
        return 'Magyar';
      case AppLocale.zh:
        return '简体中文';
      case AppLocale.zhHant:
        return '繁體中文';
      case AppLocale.ko:
        return '한국어';
      case AppLocale.es:
        return 'Español';
      case AppLocale.pt:
        return 'Português (Brasil)';
      case AppLocale.ptPt:
        return 'Português (Portugal)';
      case AppLocale.ja:
        return '日本語';
      case AppLocale.ru:
        return 'Русский';
      case AppLocale.pl:
        return 'Polski';
      case AppLocale.da:
        return 'Dansk';
      case AppLocale.nb:
        return 'Norsk bokmål';
      case AppLocale.bg:
        return 'Български';
      case AppLocale.tr:
        return 'Türkçe';
      case AppLocale.az:
        return 'Azərbaycanca';
      case AppLocale.kk:
        return 'Қазақша';
      case AppLocale.uz:
        return 'Oʻzbekcha';
    }
  }
}
