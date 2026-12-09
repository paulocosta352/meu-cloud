import 'package:material_ui/material_ui.dart';

import '../../core/errors/friendly_error.dart';
import '../../core/ui/action_lock.dart';
import '../../core/ui/draft_guard.dart';
import '../../l10n/l10n.dart';
import '../legal/legal.dart';
import 'auth_repository.dart';

/// "Criar conta" com o código de um convite. Se correr bem, o ecrã fecha
/// devolvendo o [User] com sessão já iniciada.
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key, required this.auth});

  final AuthRepository auth;

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen>
    with ActionLock<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _code = TextEditingController();
  final _username = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  /// Conta criada: o ecrã fecha-se sem perguntar.
  bool _done = false;
  bool _showPassword = false;
  String? _error;

  List<TextEditingController> get _fields => [
    _code,
    _username,
    _email,
    _password,
    _confirm,
  ];

  bool get _isDirty => !_done && _fields.any((c) => c.text.isNotEmpty);

  @override
  void dispose() {
    for (final c in _fields) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() => runLocked('submit', () async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _error = null);
    try {
      final user = await widget.auth.register(
        _code.text.trim(),
        _username.text.trim(),
        _email.text.trim(),
        _password.text,
      );
      _done = true;
      if (mounted) Navigator.of(context).pop(user);
    } catch (e, s) {
      if (mounted) setState(() => _error = friendlyError(e, s));
    }
  });

  String? _required(String? v) =>
      (v == null || v.trim().isEmpty) ? context.l10n.required : null;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final busy = isRunning('submit');
    return DraftGuard(
      isDirty: () => _isDirty,
      child: Scaffold(
        appBar: AppBar(title: Text(l.registerTitle)),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(l.registerIntro),
                  const SizedBox(height: 24),
                  TextFormField(
                    controller: _code,
                    decoration: InputDecoration(
                      labelText: l.registerCode,
                      hintText: 'XXXX-XXXX-XXXX',
                    ),
                    textCapitalization: TextCapitalization.characters,
                    autocorrect: false,
                    validator: _required,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _username,
                    decoration: InputDecoration(labelText: l.loginUsername),
                    autocorrect: false,
                    validator: _required,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _email,
                    decoration: InputDecoration(
                      labelText: l.registerEmail,
                      helperText: l.registerEmailHelp,
                    ),
                    keyboardType: TextInputType.emailAddress,
                    autocorrect: false,
                    validator: (v) => (v ?? '').trim().contains('@')
                        ? null
                        : l.registerEmailInvalid,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _password,
                    obscureText: !_showPassword,
                    decoration: InputDecoration(
                      labelText: l.password,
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
                    decoration: InputDecoration(labelText: l.registerRepeat),
                    validator: (v) =>
                        v != _password.text ? l.forgotMismatch : null,
                    onFieldSubmitted: (_) => _submit(),
                  ),
                  const SizedBox(height: 16),
                  LegalAcceptField(
                    load: widget.auth.legalText,
                    docs: const [LegalDoc.terms],
                  ),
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
                    onPressed: busy ? null : _submit,
                    child: busy
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(l.registerSubmit),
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
