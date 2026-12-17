import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';

/// The app's light theme.
ThemeData buildLightTheme() => _build(Brightness.light, AppColors.light);

/// The app's dark theme.
ThemeData buildDarkTheme() => _build(Brightness.dark, AppColors.dark);

ThemeData _build(Brightness brightness, AppColors colors) => ThemeData(
  colorSchemeSeed: seedColor,
  brightness: brightness,
  extensions: [colors],
  pageTransitionsTheme: pageTransitions,
);

/// How screens enter and leave (applies to every `MaterialPageRoute`):
/// Android with the predictive "back" gesture, iOS and macOS with the
/// native slide, Windows and Linux with slide and fade.
/// Starts from the defaults (Android and Apple are already native) and replaces
/// the Windows and Linux "zoom".
final pageTransitions = PageTransitionsTheme(
  builders: {
    ...const PageTransitionsTheme().builders,
    TargetPlatform.windows: const FadeForwardsPageTransitionsBuilder(),
    TargetPlatform.linux: const FadeForwardsPageTransitionsBuilder(),
    TargetPlatform.fuchsia: const FadeForwardsPageTransitionsBuilder(),
  },
);

extension AppColorsContext on BuildContext {
  /// The app colors for the current theme (light ones if the theme lacks them).
  AppColors get appColors =>
      Theme.of(this).extension<AppColors>() ?? AppColors.light;
}

/// Style for the button that confirms a destructive action (delete, revoke, remove):
/// red, to stand out from regular actions.
ButtonStyle destructiveButtonStyle(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  return FilledButton.styleFrom(
    backgroundColor: colors.error,
    foregroundColor: colors.onError,
  );
}
