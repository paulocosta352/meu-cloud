import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/errors/friendly_error.dart';
import '../../l10n/l10n.dart';
import '../../l10n/language_picker.dart';
import '../../l10n/language_settings.dart';
import '../../theme/theme_picker.dart';
import '../../theme/theme_settings.dart';
import '../legal/legal.dart';
import 'auth_repository.dart';

/// "A minha conta": quem está com sessão iniciada, a língua, o tema, mudar a
/// password e o email, e "Apagar conta".
class AccountScreen extends StatelessWidget {
  const AccountScreen({
    super.key,
    required this.user,
    required this.onDeleteAccount,
    this.onChangePassword,
    this.onChangeEmail,
    this.legal,
    this.onExport,
    this.onLogoutOthers,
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

  /// Se definido, mostra "Mudar password" (password atual, nova).
  final Future<void> Function(String current, String newPassword)?
  onChangePassword;

  /// Se definido, mostra "Mudar email" (password atual, novo email).
  final Future<void> Function(String current, String email)? onChangeEmail;

  /// Se definido, mostra "Termos e privacidade" e "Licença".
  final LegalLoader? legal;

  /// Se definido, mostra "Exportar os meus dados" (portabilidade, RGPD).
  final Future<void> Function(BuildContext context)? onExport;

  /// Se definido, mostra "Terminar sessão nos outros aparelhos".
  final Future<void> Function()? onLogoutOthers;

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
          if (onChangePassword != null)
            ListTile(
              leading: const Icon(Icons.password),
              title: Text(l.accountChangePassword),
              onTap: () => _changeCredential(
                context,
                title: l.accountChangePassword,
                newLabel: l.forgotNewPassword,
                isPassword: true,
                done: l.accountPasswordChanged,
                action: onChangePassword!,
              ),
            ),
          if (onChangeEmail != null)
            ListTile(
              leading: const Icon(Icons.alternate_email),
              title: Text(l.accountChangeEmail),
              onTap: () => _changeCredential(
                context,
                title: l.accountChangeEmail,
                newLabel: l.accountNewEmail,
                isPassword: false,
                done: l.accountEmailChanged,
                action: onChangeEmail!,
              ),
            ),
          if (onExport != null)
            ListTile(
              leading: const Icon(Icons.download_for_offline_outlined),
              title: Text(l.accountExport),
              subtitle: Text(l.accountExportExplain),
              onTap: () => onExport!(context),
            ),
          if (legal != null) ...[
            ListTile(
              leading: const Icon(Icons.privacy_tip_outlined),
              title: Text(l.legalTerms),
              onTap: () => showLegalDocument(context, legal!, LegalDoc.terms),
            ),
            ListTile(
              leading: const Icon(Icons.gavel_outlined),
              title: Text(l.legalLicense),
              onTap: () => showLegalDocument(context, legal!, LegalDoc.license),
            ),
          ],
          // Créditos das licenças de código aberto (o Flutter junta-as sozinho).
          ListTile(
            leading: const Icon(Icons.code),
            title: Text(l.legalOpenSource),
            onTap: () =>
                showLicensePage(context: context, applicationName: 'meu-cloud'),
          ),
          if (onLogoutOthers != null)
            ListTile(
              leading: const Icon(Icons.devices_other),
              title: Text(l.accountLogoutOthers),
              subtitle: Text(l.accountLogoutOthersExplain),
              onTap: () => _logoutOthers(context, onLogoutOthers!),
            ),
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

/// Abre o diálogo de mudar password/email e, se correu bem, avisa.
Future<void> _logoutOthers(
  BuildContext context,
  Future<void> Function() action,
) async {
  final l = context.l10n;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(l.accountLogoutOthers),
      content: Text(l.accountLogoutOthersConfirm),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(l.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(l.accountLogoutOthersAction),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  try {
    await action();
    messenger.showSnackBar(SnackBar(content: Text(l.accountLogoutOthersDone)));
  } on Exception catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('$e')));
  }
}

Future<void> _changeCredential(
  BuildContext context, {
  required String title,
  required String newLabel,
  required bool isPassword,
  required String done,
  required Future<void> Function(String current, String value) action,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    // Um toque fora por engano não deita fora as passwords escritas.
    barrierDismissible: false,
    builder: (_) => _ChangeCredentialDialog(
      title: title,
      newLabel: newLabel,
      isPassword: isPassword,
      action: action,
    ),
  );
  if (ok == true && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
  }
}

/// Password atual + novo valor (password com confirmação, ou email). Os erros
/// (password errada, email já usado) aparecem no próprio diálogo.
class _ChangeCredentialDialog extends StatefulWidget {
  const _ChangeCredentialDialog({
    required this.title,
    required this.newLabel,
    required this.isPassword,
    required this.action,
  });

  final String title;
  final String newLabel;
  final bool isPassword;
  final Future<void> Function(String current, String value) action;

  @override
  State<_ChangeCredentialDialog> createState() =>
      _ChangeCredentialDialogState();
}

class _ChangeCredentialDialogState extends State<_ChangeCredentialDialog> {
  final _formKey = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _value = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _value.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final value = widget.isPassword ? _value.text : _value.text.trim();
      await widget.action(_current.text, value);
      if (mounted) Navigator.pop(context, true);
    } catch (e, s) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = friendlyError(e, s);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      scrollable: true,
      title: Text(widget.title),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _current,
              obscureText: true,
              autofocus: true,
              enabled: !_busy,
              decoration: InputDecoration(labelText: l.accountCurrentPassword),
              validator: (v) => (v == null || v.isEmpty) ? l.required : null,
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _value,
              obscureText: widget.isPassword,
              enabled: !_busy,
              keyboardType: widget.isPassword
                  ? TextInputType.visiblePassword
                  : TextInputType.emailAddress,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: widget.newLabel,
                helperText: widget.isPassword ? l.passwordMinLength : null,
              ),
              validator: widget.isPassword
                  ? (v) =>
                        (v == null || v.length < 8) ? l.passwordMinLength : null
                  : (v) => (v ?? '').trim().contains('@')
                        ? null
                        : l.registerEmailInvalid,
            ),
            if (widget.isPassword) ...[
              const SizedBox(height: 8),
              TextFormField(
                controller: _confirm,
                obscureText: true,
                enabled: !_busy,
                decoration: InputDecoration(labelText: l.forgotRepeat),
                validator: (v) => v != _value.text ? l.forgotMismatch : null,
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(onPressed: _busy ? null : _save, child: Text(l.save)),
      ],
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
