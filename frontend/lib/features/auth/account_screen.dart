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

/// "My account": who is signed in, language, theme, changing the
/// password and email, and "Delete account".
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

  /// If set, shows the language picker.
  final LanguageSettings? language;

  /// If set, shows the theme picker.
  final ThemeSettings? theme;

  /// Deletes the account with the given password (and signs out). Throws
  /// [ApiException] if the password is wrong or this is the last admin.
  final Future<void> Function(String password) onDeleteAccount;

  /// If set, shows "Change password" (current password, new one).
  final Future<void> Function(String current, String newPassword)?
  onChangePassword;

  /// If set, shows "Change email" (current password, new email).
  final Future<void> Function(String current, String email)? onChangeEmail;

  /// If set, shows "Terms and privacy" and "License".
  final LegalLoader? legal;

  /// If set, shows "Export my data" (portability, GDPR).
  final Future<void> Function(BuildContext context)? onExport;

  /// If set, shows "Sign out of other devices".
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
          // Open-source license credits (Flutter collects them automatically).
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

/// Opens the change password/email dialog and, on success, notifies the user.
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
    // An accidental tap outside doesn't throw away the typed passwords.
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

/// Current password + new value (password with confirmation, or email). Errors
/// (wrong password, email already in use) are shown in the dialog itself.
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

/// Asks for the password before deleting. Errors (wrong password, last admin)
/// are shown in the dialog itself, so the user can try again.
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
      // Signed out: close this dialog and "My account" (the app shows the login).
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
    scrollable: true, // with the keyboard open, the dialog scrolls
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
