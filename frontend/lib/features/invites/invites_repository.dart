import '../../core/api/api_client.dart';

/// An invite (mirrors the API's `InviteInfo`). The code never comes here:
/// the server only stores the hash.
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

  /// `active`, `used` or `expired`.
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

/// Freshly created invite: the ONLY time the [code] is shown.
class CreatedInvite {
  const CreatedInvite(this.invite, this.code);

  final Invite invite;
  final String code;
}

/// Invites for new accounts (admin only).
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
