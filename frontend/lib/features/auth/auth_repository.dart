import '../../core/api/api_client.dart';
import 'token_storage.dart';

/// Utilizador autenticado (espelha o `user` da API).
class User {
  const User({required this.id, required this.username, required this.role});

  final int id;
  final String username;
  final String role;

  bool get isAdmin => role == 'admin';

  factory User.fromJson(Map<String, dynamic> json) => User(
        id: json['id'] as int,
        username: json['username'] as String,
        role: json['role'] as String,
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
    String password,
  ) async {
    final data = await _api.post(
      '/auth/register',
      data: {
        'inviteCode': inviteCode,
        'username': username,
        'password': password,
      },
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

  Future<void> logout() async {
    _api.token = null;
    await _tokens.clear();
  }

  Future<User> _startSession(Map<String, dynamic> data) async {
    final token = data['token'] as String;
    _api.token = token;
    await _tokens.save(token);
    return User.fromJson(data['user'] as Map<String, dynamic>);
  }
}