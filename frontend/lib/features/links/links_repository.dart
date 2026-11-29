import '../../core/api/api_client.dart';
import '../../l10n/l10n.dart';
import '../files/file_entry.dart';

/// Validades possíveis de um link (dias); `null` = nunca expira.
const linkExpiryOptions = <int?>[1, 7, 30, null];

String linkExpiryLabel(int? days) =>
    days == null ? strings.linkNoExpiry : strings.durationDays(days);

/// Um link público, como o dono o vê.
class ShareLink {
  const ShareLink({
    required this.id,
    required this.token,
    required this.space,
    required this.path,
    required this.name,
    required this.isFolder,
    required this.hasPassword,
    required this.createdAt,
    this.expiresAt,
  });

  final int id;
  final String token;
  final Space space;
  final String path;
  final String name;
  final bool isFolder;
  final bool hasPassword;
  final DateTime createdAt;
  final DateTime? expiresAt;

  bool isExpired(DateTime now) => expiresAt != null && !expiresAt!.isAfter(now);

  factory ShareLink.fromJson(Map<String, dynamic> json) => ShareLink(
    id: json['id'] as int,
    token: json['token'] as String,
    space: json['space'] == 'shared' ? Space.shared : Space.personal,
    path: json['path'] as String,
    name: json['name'] as String,
    isFolder: json['type'] == 'folder',
    hasPassword: json['hasPassword'] as bool,
    createdAt: DateTime.parse(json['createdAt'] as String),
    expiresAt: json['expiresAt'] == null
        ? null
        : DateTime.parse(json['expiresAt'] as String),
  );
}

/// Criar, listar e revogar links públicos.
class LinksRepository {
  LinksRepository(this._api);

  final ApiClient _api;

  /// Endereço que se envia às pessoas: a página pública da versão web.
  String urlOf(ShareLink link) => '${_api.shareBaseUrl}/s/${link.token}';

  Future<ShareLink> create(
    Space space,
    String path, {
    required int? expiresInDays,
    String? password,
  }) async {
    final data = await _api.post(
      '/links',
      query: {'space': space.name},
      data: {
        'path': path,
        'expiresInDays': expiresInDays,
        if (password != null && password.isNotEmpty) 'password': password,
      },
    );
    return ShareLink.fromJson(data['link'] as Map<String, dynamic>);
  }

  Future<List<ShareLink>> listMine() async {
    final data = await _api.get('/links');
    return [
      for (final l in data['links'] as List)
        ShareLink.fromJson(l as Map<String, dynamic>),
    ];
  }

  Future<void> revoke(int id) => _api.delete('/links/$id');
}

/// O que se sabe do item de um link público (antes ou depois da password).
class PublicItem {
  const PublicItem({
    required this.needsPassword,
    this.name = '',
    this.isFolder = false,
    this.size,
    this.mimeType,
    this.expiresAt,
  });

  final bool needsPassword;
  final String name;
  final bool isFolder;
  final int? size;
  final String? mimeType;
  final DateTime? expiresAt;

  factory PublicItem.fromJson(Map<String, dynamic> json) => PublicItem(
    needsPassword: json['needsPassword'] as bool? ?? false,
    name: json['name'] as String? ?? '',
    isFolder: json['type'] == 'folder',
    size: json['size'] as int?,
    mimeType: json['mimeType'] as String?,
    expiresAt: json['expiresAt'] == null
        ? null
        : DateTime.parse(json['expiresAt'] as String),
  );
}

/// Acesso a um link público, SEM sessão (quem recebeu o link).
class PublicLinkClient {
  PublicLinkClient(this._api, this.token);

  final ApiClient _api;
  final String token;

  /// Acesso dado pela password (links protegidos).
  String? access;

  Map<String, String> _query([String path = '']) => {
    if (path.isNotEmpty) 'path': path,
    'access': ?access,
  };

  Future<PublicItem> info() async =>
      PublicItem.fromJson(await _api.get('/public/$token', query: _query()));

  Future<void> unlock(String password) async {
    final data = await _api.post(
      '/public/$token/unlock',
      data: {'password': password},
    );
    access = data['access'] as String;
  }

  Future<List<FileEntry>> list(String path) async {
    final data = await _api.get('/public/$token/files', query: _query(path));
    return [
      for (final e in data['entries'] as List)
        FileEntry.fromJson(e as Map<String, dynamic>),
    ];
  }

  Uri downloadUrl([String path = '']) =>
      _api.uri('/public/$token/download', query: _query(path));

  Uri viewUrl([String path = '']) =>
      _api.uri('/public/$token/view', query: _query(path));

  Uri thumbnailUrl(String path) =>
      _api.uri('/public/$token/thumbnail', query: _query(path));
}
