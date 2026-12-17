import '../../core/api/api_client.dart';

/// A folder shared with a cloud user.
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

  /// Server disk folder shared by the admin (`disks` in /shares/incoming).
  factory FolderShare.disk(Map<String, dynamic> json) => FolderShare(
    id: json['id'] as int,
    name: json['name'] as String,
    owner: '',
    user: '',
    canEdit: json['canEdit'] as bool,
    isDisk: true,
  );

  final int id;

  /// Folder name.
  final String name;

  /// Path in the owner's space (only on shares I created).
  final String? path;
  final String owner;
  final String user;
  final bool canEdit;

  /// Server disk folder (not owned by a person): `?external=` in requests, deleting
  /// is permanent and you can't "leave" it.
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

/// Share personal-space folders with other cloud users.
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

  /// The shares I created.
  Future<List<FolderShare>> outgoing() => _list('/shares');

  /// Folders other people shared with me, plus the server disk folders.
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

  /// Stop sharing (owner) or leave the folder (recipient).
  Future<void> remove(int id) => _api.delete('/shares/$id');
}
