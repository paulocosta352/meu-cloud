import 'package:material_ui/material_ui.dart';

/// **The only place with the app's color values.** To tweak or add a
/// color, change it here (with light and dark versions) and screens use
/// `context.appColors.<name>`.

/// Seed color: Material 3 derives the remaining colors of both themes from it.
const Color seedColor = Colors.indigo;

/// App-specific colors (states and folders), one version per mode.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.success,
    required this.warning,
    required this.folder,
  });

  /// Succeeded / online / healthy.
  final Color success;

  /// Warning (not an error: that's `colorScheme.error`).
  final Color warning;

  /// Folder icon and the favorites star.
  final Color folder;

  static const light = AppColors(
    success: Color(0xFF2E7D32), // green.shade800
    warning: Color(0xFFB34700),
    folder: Color(0xFFFFA000), // amber.shade700
  );

  static const dark = AppColors(
    success: Color(0xFF81C784), // green.shade300
    warning: Color(0xFFFFB74D), // orange.shade300
    folder: Color(0xFFFFD54F), // amber.shade300
  );

  @override
  AppColors copyWith({Color? success, Color? warning, Color? folder}) =>
      AppColors(
        success: success ?? this.success,
        warning: warning ?? this.warning,
        folder: folder ?? this.folder,
      );

  @override
  AppColors lerp(AppColors? other, double t) {
    if (other == null) return this;
    return AppColors(
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      folder: Color.lerp(folder, other.folder, t)!,
    );
  }
}
