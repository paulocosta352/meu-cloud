import '../../core/api/api_client.dart';
import '../legal/legal.dart';
import 'token_storage.dart';

/// Utilizador autenticado (espelha o `user` da API).
class User {
  const User({
    required this.id,
    required this.username,
    required this.role,
    this.legalAccepted = true,
  });

  final int id;
  final String username;
  final String role;

  /// Já aceitou a versão atual dos Termos? (servidores antigos não dizem: sim)
  final bool legalAccepted;

  bool get isAdmin => role == 'admin';

  factory User.fromJson(Map<String, dynamic> json) => User(
    id: json['id'] as int,
    username: json['username'] as String,
    role: json['role'] as String,
    legalAccepted: json['legalAccepted'] as bool? ?? true,
  );
}

/// Login, registo, sessão guardada e logout.
class AuthRepository {
  AuthRepository(this._api, this._tokens);

  final ApiClient _api;
  final TokenStorage _tokens;

  Future<User> login(String username, String password) async {
    final data = await _api.post(
      '/auth/login',
      data: {'username': username, 'password': password},
    );
    return _startSession(data);
  }

  Future<User> register(
    String inviteCode,
    String username,
    String email,
    String password,
  ) async {
    final data = await _api.post(
      '/auth/register',
      data: {
        'inviteCode': inviteCode,
        'username': username,
        'email': email,
        'password': password,
        'acceptTerms': true,
      },
    );
    return _startSession(data);
  }

  /// "Esqueci-me da password": o servidor envia um código para o email da conta.
  /// [login] pode ser o nome de utilizador ou o email.
  Future<void> requestPasswordReset(String login) async {
    await _api.post('/auth/forgot-password', data: {'login': login});
  }

  /// Define uma nova password com o código recebido por email e inicia sessão.
  Future<User> resetPassword({
    required String login,
    required String code,
    required String newPassword,
  }) async {
    final data = await _api.post(
      '/auth/reset-password',
      data: {'login': login, 'code': code, 'newPassword': newPassword},
    );
    return _startSession(data);
  }

  /// Ao abrir a app: se houver token guardado e ainda válido, devolve o utilizador.
  Future<User?> restoreSession() async {
    final token = await _tokens.read();
    if (token == null) return null;
    _api.token = token;
    try {
      final data = await _api.get('/auth/me');
      return User.fromJson(data['user'] as Map<String, dynamic>);
    } on Exception {
      await logout(); // token expirado ou revogado
      return null;
    }
  }

  /// Muda a password da conta. O servidor termina as outras sessões e devolve
  /// um token novo para esta, que fica guardado.
  Future<void> changePassword(
    String currentPassword,
    String newPassword,
  ) async {
    final data = await _api.post(
      '/auth/change-password',
      data: {'currentPassword': currentPassword, 'newPassword': newPassword},
    );
    final token = data['token'] as String;
    _api.token = token;
    await _tokens.save(token);
  }

  /// Texto da Licença ou dos Termos (não precisa de sessão).
  Future<String> legalText(LegalDoc doc, String lang) =>
      loadLegal(_api, doc, lang);

  /// Aceita a versão atual dos Termos. Devolve o utilizador atualizado.
  Future<User> acceptLegal() async {
    final data = await _api.post('/auth/accept-legal');
    return User.fromJson(data['user'] as Map<String, dynamic>);
  }

  /// Termina a sessão em todos os outros aparelhos (ex.: telemóvel perdido). Este
  /// aparelho recebe um token novo e continua com sessão.
  Future<void> logoutOthers() async {
    final data = await _api.post('/auth/logout-others');
    final token = data['token'] as String;
    _api.token = token;
    await _tokens.save(token);
  }

  /// Muda o email da conta (usado para recuperar a password).
  Future<void> changeEmail(String currentPassword, String email) async {
    await _api.post(
      '/auth/change-email',
      data: {'currentPassword': currentPassword, 'email': email},
    );
  }

  /// Apaga a própria conta (exige a password) e esquece a sessão.
  Future<void> deleteAccount(String password) async {
    await _api.post(
      '/auth/delete-account',
      data: {'currentPassword': password},
    );
    await logout();
  }

  Future<void> logout() async {
    _api.token = null;
    await _tokens.clear();
  }

  /// Fica com a sessão que o assistente inicial devolveu (`{token, user}`).
  Future<User> startSession(Map<String, dynamic> data) => _startSession(data);

  Future<User> _startSession(Map<String, dynamic> data) async {
    final token = data['token'] as String;
    _api.token = token;
    await _tokens.save(token);
    return User.fromJson(data['user'] as Map<String, dynamic>);
  }
}
