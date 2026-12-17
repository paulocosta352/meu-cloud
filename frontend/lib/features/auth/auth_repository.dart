import '../../core/api/api_client.dart';
import '../legal/legal.dart';
import 'token_storage.dart';

/// Authenticated user (mirrors the API's `user`).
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

  /// Has the current version of the Terms been accepted? (older servers don't say: yes)
  final bool legalAccepted;

  bool get isAdmin => role == 'admin';

  factory User.fromJson(Map<String, dynamic> json) => User(
    id: json['id'] as int,
    username: json['username'] as String,
    role: json['role'] as String,
    legalAccepted: json['legalAccepted'] as bool? ?? true,
  );
}

/// Login, registration, stored session and logout.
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

  /// "Forgot password": the server sends a code to the account's email.
  /// [login] can be the username or the email.
  Future<void> requestPasswordReset(String login) async {
    await _api.post('/auth/forgot-password', data: {'login': login});
  }

  /// Sets a new password with the code received by email and signs in.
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

  /// On app start: if a stored token exists and is still valid, returns the user.
  Future<User?> restoreSession() async {
    final token = await _tokens.read();
    if (token == null) return null;
    _api.token = token;
    try {
      final data = await _api.get('/auth/me');
      return User.fromJson(data['user'] as Map<String, dynamic>);
    } on Exception {
      await logout(); // token expired or revoked
      return null;
    }
  }

  /// Changes the account password. The server ends the other sessions and returns
  /// a new token for this one, which is stored.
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

  /// License or Terms text (no session required).
  Future<String> legalText(LegalDoc doc, String lang) =>
      loadLegal(_api, doc, lang);

  /// Accepts the current version of the Terms. Returns the updated user.
  Future<User> acceptLegal() async {
    final data = await _api.post('/auth/accept-legal');
    return User.fromJson(data['user'] as Map<String, dynamic>);
  }

  /// Signs out on every other device (e.g. lost phone). This
  /// device gets a new token and stays signed in.
  Future<void> logoutOthers() async {
    final data = await _api.post('/auth/logout-others');
    final token = data['token'] as String;
    _api.token = token;
    await _tokens.save(token);
  }

  /// Changes the account email (used for password recovery).
  Future<void> changeEmail(String currentPassword, String email) async {
    await _api.post(
      '/auth/change-email',
      data: {'currentPassword': currentPassword, 'email': email},
    );
  }

  /// Deletes the user's own account (requires the password) and forgets the session.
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

  /// Adopts the session returned by the setup wizard (`{token, user}`).
  Future<User> startSession(Map<String, dynamic> data) => _startSession(data);

  Future<User> _startSession(Map<String, dynamic> data) async {
    final token = data['token'] as String;
    _api.token = token;
    await _tokens.save(token);
    return User.fromJson(data['user'] as Map<String, dynamic>);
  }
}
