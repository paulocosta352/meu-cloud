import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import 'auth_repository.dart';

/// "A minha conta": quem está com sessão iniciada e "Apagar conta".
class AccountScreen extends StatelessWidget {
  const AccountScreen({
    super.key,
    required this.user,
    required this.onDeleteAccount,
  });

  final User user;

  /// Apaga a conta com a password indicada (e termina a sessão). Lança
  /// [ApiException] se a password estiver errada ou se for o último admin.
  final Future<void> Function(String password) onDeleteAccount;

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return Scaffold(
      appBar: AppBar(title: const Text('A minha conta')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListTile(
            leading: const Icon(Icons.person),
            title: Text(user.username),
            subtitle: Text(user.isAdmin ? 'Administrador' : 'Utilizador'),
          ),
          const Divider(height: 32),
          Text(
            'Apagar a conta',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(color: error),
          ),
          const SizedBox(height: 8),
          const Text(
            'Apaga de vez a tua conta e os teus ficheiros pessoais, incluindo o '
            'Lixo, os favoritos, os links e as pastas que partilhaste. O que puseste '
            'no espaço partilhado fica, porque é de todos. Não dá para desfazer.',
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: error),
              icon: const Icon(Icons.delete_forever),
              label: const Text('Apagar conta'),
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
      setState(() => _error = 'Escreve a tua password');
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
    title: const Text('Apagar a conta de vez?'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Para confirmar, escreve a tua password.'),
        const SizedBox(height: 12),
        TextField(
          controller: _password,
          obscureText: true,
          autofocus: true,
          enabled: !_busy,
          decoration: InputDecoration(
            labelText: 'Password',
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
        child: const Text('Cancelar'),
      ),
      FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
        onPressed: _busy ? null : _delete,
        child: const Text('Apagar conta'),
      ),
    ],
  );
}
