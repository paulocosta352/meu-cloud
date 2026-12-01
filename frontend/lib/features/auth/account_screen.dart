import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../l10n/l10n.dart';
import '../../l10n/language_picker.dart';
import '../../l10n/language_settings.dart';
import '../../theme/theme_picker.dart';
import '../../theme/theme_settings.dart';
import 'auth_repository.dart';

/// "A minha conta": quem está com sessão iniciada, a língua, o tema e "Apagar conta".
class AccountScreen extends StatelessWidget {
  const AccountScreen({
    super.key,
    required this.user,
    required this.onDeleteAccount,
    this.language,
    this.theme,
  });

  final User user;

  /// Se definido, mostra o seletor de língua.
  final LanguageSettings? language;

  /// Se definido, mostra o seletor de tema.
  final ThemeSettings? theme;

  /// Apaga a conta com a password indicada (e termina a sessão). Lança
  /// [ApiException] se a password estiver errada ou se for o último admin.
  final Future<void> Function(String password) onDeleteAccount;

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l.accountTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListTile(
            leading: const Icon(Icons.person),
            title: Text(user.username),
            subtitle: Text(user.isAdmin ? l.roleAdmin : l.roleUser),
          ),
          if (language != null) LanguagePicker(settings: language!),
          if (theme != null) ThemePicker(settings: theme!),
          const Divider(height: 32),
          Text(
            l.accountDeleteSection,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(color: error),
          ),
          const SizedBox(height: 8),
          Text(l.accountDeleteExplain),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: error),
              icon: const Icon(Icons.delete_forever),
              label: Text(l.accountDelete),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => _ConfirmDeleteDialog(onDelete: onDeleteAccount),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Pede a password antes de apagar. Erros (password errada, último admin)
/// aparecem no próprio diálogo, para se poder tentar outra vez.
class _ConfirmDeleteDialog extends StatefulWidget {
  const _ConfirmDeleteDialog({required this.onDelete});

  final Future<void> Function(String password) onDelete;

  @override
  State<_ConfirmDeleteDialog> createState() => _ConfirmDeleteDialogState();
}

class _ConfirmDeleteDialogState extends State<_ConfirmDeleteDialog> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_password.text.isEmpty) {
      setState(() => _error = context.l10n.accountTypePassword);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onDelete(_password.text);
      // A sessão terminou: fecha este diálogo e "A minha conta" (a app mostra o login).
      if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true, // com o teclado aberto, o diálogo faz scroll
    title: Text(context.l10n.accountDeleteConfirm),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(context.l10n.accountDeleteConfirmText),
        const SizedBox(height: 12),
        TextField(
          controller: _password,
          obscureText: true,
          autofocus: true,
          enabled: !_busy,
          decoration: InputDecoration(
            labelText: context.l10n.password,
            errorText: _error,
            errorMaxLines: 3,
          ),
          onSubmitted: (_) => _delete(),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: Text(context.l10n.cancel),
      ),
      FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
        onPressed: _busy ? null : _delete,
        child: Text(context.l10n.accountDelete),
      ),
    ],
  );
}
