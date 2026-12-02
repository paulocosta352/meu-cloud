import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../l10n/l10n.dart';
import 'auth_repository.dart';
import '../../core/ui/draft_guard.dart';

/// Recuperar a password em 2 passos:
///  1. o utilizador indica o nome ou email e o servidor envia um código por email;
///  2. escreve o código e a nova password. Se correr bem, o ecrã fecha devolvendo o
///     [User] com sessão já iniciada.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({
    super.key,
    required this.auth,
    this.initialLogin = '',
  });

  final AuthRepository auth;
  final String initialLogin;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _login = TextEditingController(text: widget.initialLogin);
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  /// Password mudada: o ecrã fecha-se sem perguntar.
  bool _done = false;

  bool get _isDirty =>
      !_done && [_code, _password, _confirm].any((c) => c.text.isNotEmpty);

  bool _codeSent = false;
  bool _loading = false;
  bool _showPassword = false;
  String? _error;

  @override
  void dispose() {
    _login.dispose();
    _code.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  /// Corre uma ação com o estado de "a carregar" e mostra o erro da API, se houver.
  Future<void> _run(
    Future<void> Function() action, {
    bool validate = true,
  }) async {
    if (validate && !_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await action();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // Reenvio no passo 2: o login já foi validado no passo 1 e está bloqueado;
  // validar o formulário todo falharia por causa do código/passwords vazios.
  Future<void> _resendCode() => _run(() async {
    await widget.auth.requestPasswordReset(_login.text.trim());
  }, validate: false);

  Future<void> _sendCode() => _run(() async {
    await widget.auth.requestPasswordReset(_login.text.trim());
    if (mounted) setState(() => _codeSent = true);
  });

  Future<void> _resetPassword() => _run(() async {
    final user = await widget.auth.resetPassword(
      login: _login.text.trim(),
      code: _code.text.trim(),
      newPassword: _password.text,
    );
    _done = true;
    if (mounted) Navigator.of(context).pop(user);
  });

  String? _required(String? v) =>
      (v == null || v.trim().isEmpty) ? context.l10n.required : null;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return DraftGuard(
      isDirty: () => _isDirty,
      child: Scaffold(
        appBar: AppBar(title: Text(l.forgotTitle)),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(_codeSent ? l.forgotCodeSent : l.forgotIntro),
                  const SizedBox(height: 24),
                  TextFormField(
                    controller: _login,
                    enabled: !_codeSent,
                    decoration: InputDecoration(labelText: l.forgotLogin),
                    autocorrect: false,
                    keyboardType: TextInputType.emailAddress,
                    validator: _required,
                  ),
                  if (_codeSent) ...[
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _code,
                      decoration: InputDecoration(labelText: l.forgotCode),
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      validator: (v) =>
                          RegExp(r'^\d{6}$').hasMatch(v?.trim() ?? '')
                          ? null
                          : l.forgotCodeInvalid,
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _password,
                      obscureText: !_showPassword,
                      decoration: InputDecoration(
                        labelText: l.forgotNewPassword,
                        helperText: l.passwordMinLength,
                        suffixIcon: IconButton(
                          icon: Icon(
                            _showPassword
                                ? Icons.visibility_off
                                : Icons.visibility,
                          ),
                          tooltip: _showPassword
                              ? l.passwordHide
                              : l.passwordShow,
                          onPressed: () =>
                              setState(() => _showPassword = !_showPassword),
                        ),
                      ),
                      validator: (v) => (v == null || v.length < 8)
                          ? l.passwordMinLength
                          : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _confirm,
                      obscureText: !_showPassword,
                      decoration: InputDecoration(labelText: l.forgotRepeat),
                      validator: (v) =>
                          v != _password.text ? l.forgotMismatch : null,
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _loading
                        ? null
                        : (_codeSent ? _resetPassword : _sendCode),
                    child: _loading
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(_codeSent ? l.forgotSave : l.forgotSend),
                  ),
                  if (_codeSent)
                    TextButton(
                      onPressed: _loading ? null : _resendCode,
                      child: Text(l.forgotResend),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
