import '../../core/api/api_client.dart';

/// Uma pasta partilhada com uma pessoa da cloud.
class FolderShare {
  const FolderShare({
    required this.id,
    required this.name,
    required this.owner,
    required this.user,
    required this.canEdit,
    this.path,
    this.isDisk = false,
  });

  /// Pasta de um disco do servidor que o admin partilhou (`disks` em /shares/incoming).
  factory FolderShare.disk(Map<String, dynamic> json) => FolderShare(
    id: json['id'] as int,
    name: json['name'] as String,
    owner: '',
    user: '',
    canEdit: json['canEdit'] as bool,
    isDisk: true,
  );

  final int id;

  /// Nome da pasta.
  final String name;

  /// Caminho no espaço do dono (só nas partilhas que eu criei).
  final String? path;
  final String owner;
  final String user;
  final bool canEdit;

  /// Pasta de um disco do servidor (não é de uma pessoa): `?external=` nos pedidos, apagar
  /// é definitivo e não se pode "sair" dela.
  final bool isDisk;

  factory FolderShare.fromJson(Map<String, dynamic> json) => FolderShare(
    id: json['id'] as int,
    name: json['name'] as String,
    path: json['path'] as String?,
    owner: json['owner'] as String,
    user: json['user'] as String,
    canEdit: json['canEdit'] as bool,
  );
}

/// Partilhar pastas do espaço pessoal com outras pessoas da cloud.
class SharesRepository {
  SharesRepository(this._api);

  final ApiClient _api;

  Future<FolderShare> share(
    String path,
    String username, {
    required bool canEdit,
  }) async {
    final data = await _api.post(
      '/shares',
      data: {'path': path, 'username': username, 'canEdit': canEdit},
    );
    return FolderShare.fromJson(data['share'] as Map<String, dynamic>);
  }

  /// As partilhas que eu criei.
  Future<List<FolderShare>> outgoing() => _list('/shares');

  /// As pastas que outras pessoas partilharam comigo e as dos discos do servidor.
  Future<List<FolderShare>> incoming() async {
    final data = await _api.get('/shares/incoming');
    return [
      for (final s in data['shares'] as List)
        FolderShare.fromJson(s as Map<String, dynamic>),
      for (final d in (data['disks'] as List?) ?? const [])
        FolderShare.disk(d as Map<String, dynamic>),
    ];
  }

  Future<List<FolderShare>> _list(String path) async {
    final data = await _api.get(path);
    return [
      for (final s in data['shares'] as List)
        FolderShare.fromJson(s as Map<String, dynamic>),
    ];
  }

  Future<void> setCanEdit(int id, bool canEdit) =>
      _api.put('/shares/$id', data: {'canEdit': canEdit});

  /// Deixar de partilhar (dono) ou sair da pasta (quem recebeu).
  Future<void> remove(int id) => _api.delete('/shares/$id');
}
