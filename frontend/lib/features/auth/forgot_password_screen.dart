import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import 'auth_repository.dart';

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
    if (mounted) Navigator.of(context).pop(user);
  });

  String? _required(String? v) =>
      (v == null || v.trim().isEmpty) ? 'Obrigatório' : null;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Recuperar password')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _codeSent
                      ? 'Se a conta existir e tiver email, enviámos um código de '
                            '6 dígitos. Escreve-o abaixo com a nova password.'
                      : 'Indica o teu nome de utilizador ou email. Vamos enviar '
                            'um código para o email da conta.',
                ),
                const SizedBox(height: 24),
                TextFormField(
                  controller: _login,
                  enabled: !_codeSent,
                  decoration: const InputDecoration(
                    labelText: 'Utilizador ou email',
                  ),
                  autocorrect: false,
                  keyboardType: TextInputType.emailAddress,
                  validator: _required,
                ),
                if (_codeSent) ...[
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _code,
                    decoration: const InputDecoration(
                      labelText: 'Código (6 dígitos)',
                    ),
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    validator: (v) =>
                        RegExp(r'^\d{6}$').hasMatch(v?.trim() ?? '')
                        ? null
                        : 'O código tem 6 dígitos',
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _password,
                    obscureText: !_showPassword,
                    decoration: InputDecoration(
                      labelText: 'Nova password',
                      helperText: 'Pelo menos 8 caracteres',
                      suffixIcon: IconButton(
                        icon: Icon(
                          _showPassword
                              ? Icons.visibility_off
                              : Icons.visibility,
                        ),
                        tooltip: _showPassword
                            ? 'Esconder password'
                            : 'Mostrar password',
                        onPressed: () =>
                            setState(() => _showPassword = !_showPassword),
                      ),
                    ),
                    validator: (v) => (v == null || v.length < 8)
                        ? 'Pelo menos 8 caracteres'
                        : null,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _confirm,
                    obscureText: !_showPassword,
                    decoration: const InputDecoration(
                      labelText: 'Repetir nova password',
                    ),
                    validator: (v) => v != _password.text
                        ? 'As passwords não coincidem'
                        : null,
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
                      : Text(
                          _codeSent ? 'Guardar nova password' : 'Enviar código',
                        ),
                ),
                if (_codeSent)
                  TextButton(
                    onPressed: _loading ? null : _resendCode,
                    child: const Text('Não recebi — enviar outro código'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
