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
  pageTransitionsTheme: pageTransitions,
);

/// Como os ecrãs entram e saem (vale para todos os `MaterialPageRoute`):
/// Android com o gesto "voltar" que mostra o ecrã anterior, iOS e macOS com o
/// deslizar nativo, Windows e Linux a deslizar e desvanecer.
/// Parte das de origem (Android e Apple já são as nativas) e troca o "zoom"
/// do Windows e do Linux.
final pageTransitions = PageTransitionsTheme(
  builders: {
    ...const PageTransitionsTheme().builders,
    TargetPlatform.windows: const FadeForwardsPageTransitionsBuilder(),
    TargetPlatform.linux: const FadeForwardsPageTransitionsBuilder(),
    TargetPlatform.fuchsia: const FadeForwardsPageTransitionsBuilder(),
  },
);

extension AppColorsContext on BuildContext {
  /// As cores da app no tema atual (as claras se o tema não as tiver).
  AppColors get appColors =>
      Theme.of(this).extension<AppColors>() ?? AppColors.light;
}

/// Estilo do botão que confirma uma ação perigosa (apagar, revogar, remover):
/// vermelho, para se distinguir das ações normais.
ButtonStyle destructiveButtonStyle(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  return FilledButton.styleFrom(
    backgroundColor: colors.error,
    foregroundColor: colors.onError,
  );
}
