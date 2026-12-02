import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/api/server_settings.dart';
import '../../l10n/l10n.dart';
import '../../l10n/language_picker.dart';
import '../../l10n/language_settings.dart';
import 'auth_repository.dart';
import 'forgot_password_screen.dart';
import 'register_screen.dart';
import '../../core/errors/friendly_error.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.auth,
    required this.onLoggedIn,
    this.server,
    this.language,
    this.onServerReady,
  });

  /// Chamado depois de ligar ao servidor (telemóvel). Devolve `true` se o servidor ainda
  /// não está configurado e a app abriu o assistente (o login não continua).
  final Future<bool> Function()? onServerReady;

  final AuthRepository auth;

  /// Se definido, mostra o seletor de língua.
  final LanguageSettings? language;

  /// Se definido, mostra o campo "Servidor" (telemóvel). Na web é `null`:
  /// a API é o próprio servidor que serviu a página.
  final ServerSettings? server;
  final void Function(User user) onLoggedIn;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _server = TextEditingController(text: widget.server?.current);
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _loading = false;
  bool _showPassword = false;
  String? _error;

  /// Liga-se ao servidor escrito no campo. Devolve `false` (e mostra o erro) se falhar.
  Future<bool> _connectServer() async {
    final server = widget.server;
    if (server == null) return true;
    try {
      await server.connect(ServerSettings.normalize(_server.text)!);
      if (await widget.onServerReady?.call() ?? false) return false;
      return true;
    } on ApiException {
      setState(() => _error = context.l10n.loginServerError);
      return false;
    }
  }

  Future<void> _forgotPassword() => _openAuthScreen(
    (_) => ForgotPasswordScreen(
      auth: widget.auth,
      initialLogin: _username.text.trim(),
    ),
  );

  Future<void> _register() =>
      _openAuthScreen((_) => RegisterScreen(auth: widget.auth));

  /// Abre "Esqueci-me" ou "Criar conta" (primeiro liga ao servidor, se for
  /// preciso). Se o ecrã devolver um utilizador, já tem sessão: entra na app.
  Future<void> _openAuthScreen(WidgetBuilder builder) async {
    if (widget.server != null) {
      if (ServerSettings.normalize(_server.text) == null) {
        _formKey.currentState!.validate();
        return;
      }
      setState(() {
        _loading = true;
        _error = null;
      });
      final ok = await _connectServer();
      if (!mounted) return;
      setState(() => _loading = false);
      if (!ok) return;
    }
    final user = await Navigator.of(context)
        .push<User>(MaterialPageRoute(builder: builder));
    if (user != null) widget.onLoggedIn(user);
  }

  @override
  void dispose() {
    _server.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (!await _connectServer()) return;
      final user = await widget.auth.login(
        _username.text.trim(),
        _password.text,
      );
      widget.onLoggedIn(user);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      // Ex.: falha ao guardar a sessão no dispositivo. Nunca falhar em silêncio.
      setState(() => _error = context.l10n.loginFailed(friendlyError(e)));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.cloud, size: 72),
                  const SizedBox(height: 8),
                  Text(
                    l.appTitle,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 32),
                  if (widget.server != null) ...[
                    TextFormField(
                      controller: _server,
                      decoration: InputDecoration(
                        labelText: l.loginServer,
                        hintText: l.loginServerHint,
                      ),
                      autocorrect: false,
                      keyboardType: TextInputType.url,
                      textInputAction: TextInputAction.next,
                      validator: (v) =>
                          ServerSettings.normalize(v ?? '') == null
                          ? l.loginServerInvalid
                          : null,
                    ),
                    const SizedBox(height: 16),
                  ],
                  TextFormField(
                    controller: _username,
                    decoration: InputDecoration(labelText: l.loginUsername),
                    autocorrect: false,
                    textInputAction: TextInputAction.next,
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? l.required : null,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _password,
                    decoration: InputDecoration(
                      labelText: l.password,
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
                    obscureText: !_showPassword,
                    onFieldSubmitted: (_) => _submit(),
                    validator: (v) =>
                        (v == null || v.isEmpty) ? l.required : null,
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
                    onPressed: _loading ? null : _submit,
                    child: _loading
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(l.loginSubmit),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _loading ? null : _forgotPassword,
                    child: Text(l.loginForgot),
                  ),
                  TextButton(
                    onPressed: _loading ? null : _register,
                    child: Text(l.loginHaveInvite),
                  ),
                  if (widget.language != null) ...[
                    const SizedBox(height: 16),
                    LanguagePicker(settings: widget.language!),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
