import 'package:material_ui/material_ui.dart';

import 'app_localizations.dart';

export 'app_localizations.dart';

/// App languages. Strings live in `app_<code>.arb` (one per language, with the same
/// keys); code only uses the key (e.g. `context.l10n.cancel`), never the text.
///
/// To add a language: copy `app_en.arb` to `app_<code>.arb` and translate it.
/// `flutter gen-l10n` (runs automatically on build) generates the rest.
const defaultLocale = Locale('pt');

/// App strings plus the Material translations (buttons, dates, text fields...).
/// Material ones come from `material_ui`: the list gen-l10n generates
/// (`AppLocalizations.localizationsDelegates`) uses the old flutter_localizations ones,
/// which no longer work with material_ui widgets.
const appLocalizationsDelegates = <LocalizationsDelegate<dynamic>>[
  AppLocalizations.delegate,
  ...GlobalMaterialLocalizations.delegates,
];

/// Strings in the current language, for code without a `BuildContext` (error messages,
/// formatting, background backup). The app keeps it in sync with the UI language.
AppLocalizations strings = lookupAppLocalizations(defaultLocale);

extension L10nContext on BuildContext {
  /// Strings in the UI language. Without loaded translations (e.g. a test that doesn't
  /// set them up), falls back to [strings].
  AppLocalizations get l10n => AppLocalizations.of(this) ?? strings;
}

/// The language to use: the one the user chose or, if none, the first device
/// language the app supports. If none match, Portuguese.
Locale resolveLocale(String? chosen, List<Locale>? device) {
  final supported = AppLocalizations.supportedLocales;
  bool has(String code) => supported.any((l) => l.languageCode == code);
  if (chosen != null && has(chosen)) return Locale(chosen);
  for (final locale in device ?? const <Locale>[]) {
    if (has(locale.languageCode)) return Locale(locale.languageCode);
  }
  return defaultLocale;
}

/// Each language's name in that language (for the picker).
String languageName(String code) => switch (code) {
  'pt' => 'Português',
  'en' => 'English',
  _ => code,
};
