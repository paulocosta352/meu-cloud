import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/api/server_settings.dart';
import 'auth_repository.dart';
import 'forgot_password_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.auth,
    required this.onLoggedIn,
    this.server,
  });

  final AuthRepository auth;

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
      return true;
    } on ApiException {
      setState(() => _error = 'Não foi possível ligar ao servidor');
      return false;
    }
  }

  Future<void> _forgotPassword() async {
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
    final user = await Navigator.of(context).push<User>(
      MaterialPageRoute(
        builder: (_) => ForgotPasswordScreen(
          auth: widget.auth,
          initialLogin: _username.text.trim(),
        ),
      ),
    );
    // Se definiu uma nova password, já entrou: segue diretamente para a app.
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
      setState(() => _error = 'Não foi possível iniciar sessão ($e)');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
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
                    'Meu Cloud',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 32),
                  if (widget.server != null) ...[
                    TextFormField(
                      controller: _server,
                      decoration: const InputDecoration(
                        labelText: 'Servidor',
                        hintText: 'ex.: 100.116.60.28:3000',
                      ),
                      autocorrect: false,
                      keyboardType: TextInputType.url,
                      textInputAction: TextInputAction.next,
                      validator: (v) =>
                          ServerSettings.normalize(v ?? '') == null
                          ? 'Endereço inválido'
                          : null,
                    ),
                    const SizedBox(height: 16),
                  ],
                  TextFormField(
                    controller: _username,
                    decoration: const InputDecoration(labelText: 'Utilizador'),
                    autocorrect: false,
                    textInputAction: TextInputAction.next,
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _password,
                    decoration: InputDecoration(
                      labelText: 'Password',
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
                    obscureText: !_showPassword,
                    onFieldSubmitted: (_) => _submit(),
                    validator: (v) =>
                        (v == null || v.isEmpty) ? 'Obrigatório' : null,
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
                        : const Text('Entrar'),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _loading ? null : _forgotPassword,
                    child: const Text('Esqueci-me da password'),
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
