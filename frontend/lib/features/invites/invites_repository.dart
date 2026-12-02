import '../../core/api/api_client.dart';

/// Um convite (espelha o `InviteInfo` da API). O código nunca vem aqui:
/// o servidor só guarda o hash.
class Invite {
  const Invite({
    required this.id,
    required this.role,
    required this.status,
    required this.createdAt,
    required this.expiresAt,
  });

  final int id;
  final String role;

  /// `active`, `used` ou `expired`.
  final String status;
  final DateTime createdAt;
  final DateTime expiresAt;

  bool get isActive => status == 'active';

  factory Invite.fromJson(Map<String, dynamic> json) => Invite(
    id: json['id'] as int,
    role: json['role'] as String,
    status: json['status'] as String,
    createdAt: DateTime.parse(json['createdAt'] as String),
    expiresAt: DateTime.parse(json['expiresAt'] as String),
  );
}

/// Convite acabado de criar: é a ÚNICA vez que o [code] aparece.
class CreatedInvite {
  const CreatedInvite(this.invite, this.code);

  final Invite invite;
  final String code;
}

/// Convites para novas contas (só admin).
class InvitesRepository {
  InvitesRepository(this._api);

  final ApiClient _api;

  static const defaultDays = 7;
  static const maxDays = 30;

  Future<List<Invite>> list() async {
    final data = await _api.get('/invites');
    return (data['invites'] as List)
        .map((e) => Invite.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<CreatedInvite> create({
    int days = defaultDays,
    String role = 'user',
  }) async {
    final data = await _api.post(
      '/invites',
      data: {'expiresInDays': days, 'role': role},
    );
    final json = data['invite'] as Map<String, dynamic>;
    return CreatedInvite(Invite.fromJson(json), json['code'] as String);
  }

  Future<void> revoke(int id) async {
    await _api.delete('/invites/$id');
  }
}
