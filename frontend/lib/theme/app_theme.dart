import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';

/// Tema claro da app.
ThemeData buildLightTheme() => _build(Brightness.light, AppColors.light);

/// Tema escuro da app.
ThemeData buildDarkTheme() => _build(Brightness.dark, AppColors.dark);

ThemeData _build(Brightness brightness, AppColors colors) => ThemeData(
  colorSchemeSeed: seedColor,
  brightness: brightness,
  extensions: [colors],
);

extension AppColorsContext on BuildContext {
  /// As cores da app no tema atual (as claras se o tema não as tiver).
  AppColors get appColors =>
      Theme.of(this).extension<AppColors>() ?? AppColors.light;
}
