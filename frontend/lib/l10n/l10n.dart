import 'package:material_ui/material_ui.dart';

import 'app_localizations.dart';

export 'app_localizations.dart';

/// Línguas da app. As frases estão em `app_<código>.arb` (uma por língua, com as mesmas
/// chaves); o código usa só a chave (ex.: `context.l10n.cancel`), nunca o texto.
///
/// Para acrescentar uma língua: copiar `app_en.arb` para `app_<código>.arb` e traduzir.
/// O `flutter gen-l10n` (corre sozinho no build) gera o resto.
const defaultLocale = Locale('pt');

/// As frases da app e as traduções do Material (botões, datas, campos de texto...).
/// As do Material vêm do `material_ui`: a lista que o gen-l10n gera
/// (`AppLocalizations.localizationsDelegates`) usa as antigas do flutter_localizations,
/// que já não servem aos widgets do material_ui.
const appLocalizationsDelegates = <LocalizationsDelegate<dynamic>>[
  AppLocalizations.delegate,
  ...GlobalMaterialLocalizations.delegates,
];

/// Frases na língua atual, para o código que não tem um `BuildContext` (mensagens de erro,
/// formatos, backup em segundo plano). A app mantém-na igual à língua do ecrã.
AppLocalizations strings = lookupAppLocalizations(defaultLocale);

extension L10nContext on BuildContext {
  /// Frases na língua do ecrã. Sem traduções carregadas (ex.: um teste que não as
  /// configura), usa [strings].
  AppLocalizations get l10n => AppLocalizations.of(this) ?? strings;
}

/// A língua a usar: a escolhida pela pessoa ou, se não escolheu, a primeira do
/// dispositivo que a app tenha. Se nenhuma existir, português.
Locale resolveLocale(String? chosen, List<Locale>? device) {
  final supported = AppLocalizations.supportedLocales;
  bool has(String code) => supported.any((l) => l.languageCode == code);
  if (chosen != null && has(chosen)) return Locale(chosen);
  for (final locale in device ?? const <Locale>[]) {
    if (has(locale.languageCode)) return Locale(locale.languageCode);
  }
  return defaultLocale;
}

/// Nome de cada língua na própria língua (para o seletor).
String languageName(String code) => switch (code) {
  'pt' => 'Português',
  'en' => 'English',
  _ => code,
};
