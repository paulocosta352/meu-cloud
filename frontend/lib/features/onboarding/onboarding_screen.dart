import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../l10n/language_picker.dart';
import '../../l10n/language_settings.dart';
import '../../theme/fade_switch.dart';

/// Tutorial de boas-vindas: poucos ecrãs a deslizar com o essencial da app.
/// Aparece da primeira vez que alguém entra neste aparelho e pode rever-se em
/// Mais → "Como usar a Meu Cloud". [onDone] corre ao saltar ou ao terminar.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    super.key,
    required this.isAdmin,
    required this.photoBackup,
    required this.onDone,
    this.language,
  });

  /// Mostra também o ecrã para quem gere o servidor.
  final bool isAdmin;

  /// O aparelho faz backup de fotos (telemóvel): explica onde se liga.
  final bool photoBackup;
  final VoidCallback onDone;

  /// Se definido, mostra a escolha da língua no topo.
  final LanguageSettings? language;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pages = PageController();
  int _index = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  List<(IconData, String, String)> _steps(AppLocalizations l) => [
    (Icons.cloud_outlined, l.onboardingWelcomeTitle, l.onboardingWelcomeBody),
    (Icons.upload_file, l.onboardingFilesTitle, l.onboardingFilesBody),
    (
      Icons.photo_library_outlined,
      l.onboardingPhotosTitle,
      widget.photoBackup
          ? '${l.onboardingPhotosBody}\n\n${l.onboardingPhotosBackup}'
          : l.onboardingPhotosBody,
    ),
    (Icons.share_outlined, l.onboardingShareTitle, l.onboardingShareBody),
    if (widget.isAdmin)
      (
        Icons.admin_panel_settings_outlined,
        l.onboardingAdminTitle,
        l.onboardingAdminBody,
      ),
  ];

  void _next(int count) {
    if (_index >= count - 1) {
      widget.onDone();
      return;
    }
    _pages.nextPage(duration: stateAnimationDuration, curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final steps = _steps(l);
    final last = _index == steps.length - 1;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  if (widget.language != null)
                    LanguagePicker(settings: widget.language!, compact: true),
                  const Spacer(),
                  last
                      ? const SizedBox(height: 48)
                      : TextButton(
                          onPressed: widget.onDone,
                          child: Text(l.onboardingSkip),
                        ),
                ],
              ),
            ),
            Expanded(
              child: PageView(
                controller: _pages,
                onPageChanged: (i) => setState(() => _index = i),
                children: [
                  for (final (icon, title, body) in steps)
                    Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(horizontal: 32),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 480),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CircleAvatar(
                                radius: 56,
                                backgroundColor: colors.primaryContainer,
                                foregroundColor: colors.onPrimaryContainer,
                                child: Icon(icon, size: 56),
                              ),
                              const SizedBox(height: 32),
                              Text(
                                title,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.headlineSmall,
                              ),
                              const SizedBox(height: 16),
                              Text(
                                body,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            // Pontos: em que passo estamos.
            Semantics(
              label: l.onboardingStep(_index + 1, steps.length),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < steps.length; i++)
                    AnimatedContainer(
                      duration: stateAnimationDuration,
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: i == _index ? 24 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: i == _index
                            ? colors.primary
                            : colors.outlineVariant,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  onPressed: () => _next(steps.length),
                  child: Text(last ? l.onboardingStart : l.onboardingNext),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
