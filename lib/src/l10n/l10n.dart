import 'package:flutter/widgets.dart';

import 'generated/app_localizations.dart';

export 'generated/app_localizations.dart';

extension LocalizedContext on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
}

/// A text that is translated at the moment it is shown, so code without a
/// `BuildContext` can produce it and a language change also reaches it.
typedef LocalizedText = String Function(AppLocalizations l10n);

/// The choices in the settings. Each language is listed under its own name, so
/// it can be found while the app shows a language the reader does not know.
enum AppLanguage {
  system,
  simplifiedChinese('简体中文', Locale('zh')),
  traditionalChinese(
    '繁體中文',
    Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
  ),
  japanese('日本語', Locale('ja')),
  english('English', Locale('en')),
  korean('한국어', Locale('ko'));

  const AppLanguage([this.nativeName, this.locale]);

  /// Null for [system], whose label is translated instead.
  final String? nativeName;

  /// Null for [system].
  final Locale? locale;
}

/// The best supported language for the languages of the operating system.
///
/// Flutter's own matching would show Simplified Chinese to `zh-TW` and `zh-HK`,
/// because these tags do not name the script.
Locale resolveSystemLocale(List<Locale>? preferred) {
  for (final locale in preferred ?? const <Locale>[]) {
    switch (locale.languageCode) {
      case 'zh':
        final traditional = locale.scriptCode == null
            ? const {'TW', 'HK', 'MO'}.contains(locale.countryCode)
            : locale.scriptCode == 'Hant';
        return traditional
            ? AppLanguage.traditionalChinese.locale!
            : AppLanguage.simplifiedChinese.locale!;
      case 'ja' || 'en' || 'ko':
        return Locale(locale.languageCode);
    }
  }
  return AppLanguage.english.locale!;
}

/// For the few texts that are needed before there is any widget.
AppLocalizations systemLocalizations() => lookupAppLocalizations(
  resolveSystemLocale(WidgetsBinding.instance.platformDispatcher.locales),
);
