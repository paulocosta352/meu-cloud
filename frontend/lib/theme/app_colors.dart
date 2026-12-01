import 'package:material_ui/material_ui.dart';

/// **O único sítio com valores de cor da app.** Para afinar ou acrescentar uma
/// cor, muda-se aqui (com a versão clara e a escura) e os ecrãs usam
/// `context.appColors.<nome>`.

/// Cor-base: o Material 3 gera a partir dela as restantes cores dos dois temas.
const Color seedColor = Colors.indigo;

/// Cores próprias da app (estados e pastas), uma versão para cada modo.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.success,
    required this.warning,
    required this.folder,
  });

  /// Correu bem / ligado / saudável.
  final Color success;

  /// Atenção (sem ser erro: esse é `colorScheme.error`).
  final Color warning;

  /// Ícone das pastas e a estrela dos favoritos.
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
