import 'package:material_ui/material_ui.dart';

import 'l10n.dart';
import 'language_settings.dart';

/// Escolher a língua: a do dispositivo (por defeito) ou uma das da app.
class LanguagePicker extends StatelessWidget {
  const LanguagePicker({
    super.key,
    required this.settings,
    this.compact = false,
  });

  final LanguageSettings settings;

  /// Só o ícone e a língua escolhida, numa linha (ex.: no topo do tutorial).
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final codes = [
      for (final locale in AppLocalizations.supportedLocales)
        locale.languageCode,
    ];
    return ValueListenableBuilder<String?>(
      valueListenable: settings,
      builder: (context, chosen, _) => PopupMenuButton<String>(
        tooltip: l.language,
        initialValue: chosen ?? '',
        onSelected: (code) => settings.choose(code.isEmpty ? null : code),
        itemBuilder: (_) => [
          PopupMenuItem(value: '', child: Text(l.languageDevice)),
          for (final code in codes)
            PopupMenuItem(value: code, child: Text(languageName(code))),
        ],
        child: compact
            ? Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.language, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      chosen == null ? l.languageDevice : languageName(chosen),
                    ),
                  ],
                ),
              )
            : ListTile(
                leading: const Icon(Icons.language),
                title: Text(l.language),
                subtitle: Text(
                  chosen == null ? l.languageDevice : languageName(chosen),
                ),
              ),
      ),
    );
  }
}
