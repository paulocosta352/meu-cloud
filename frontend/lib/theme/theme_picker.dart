import 'package:material_ui/material_ui.dart';

import '../l10n/l10n.dart';
import 'theme_settings.dart';

/// Escolher o tema: o do dispositivo (por defeito), claro ou escuro.
class ThemePicker extends StatelessWidget {
  const ThemePicker({super.key, required this.settings});

  final ThemeSettings settings;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    String label(ThemeMode mode) => switch (mode) {
      ThemeMode.system => l.themeDevice,
      ThemeMode.light => l.themeLight,
      ThemeMode.dark => l.themeDark,
    };
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: settings,
      builder: (context, chosen, _) => PopupMenuButton<ThemeMode>(
        tooltip: l.theme,
        initialValue: chosen,
        onSelected: settings.choose,
        itemBuilder: (_) => [
          for (final mode in ThemeMode.values)
            PopupMenuItem(value: mode, child: Text(label(mode))),
        ],
        child: ListTile(
          leading: const Icon(Icons.brightness_6),
          title: Text(l.theme),
          subtitle: Text(label(chosen)),
        ),
      ),
    );
  }
}
