import '../../core/api/api_client.dart';
import '../setup/setup_repository.dart';

/// Who sees the folder besides the chosen people.
enum EveryoneAccess { none, view, edit }

/// A person's access to a disk folder.
class ExternalAccess {
  const ExternalAccess({
    required this.userId,
    required this.username,
    required this.canEdit,
  });

  final int userId;
  final String username;
  final bool canEdit;
}

/// A folder on a server disk added to the cloud (as the admin sees it).
class ExternalFolder {
  const ExternalFolder({
    required this.id,
    required this.name,
    required this.path,
    required this.everyone,
    required this.available,
    required this.access,
  });

  final int id;
  final String name;
  final String path;
  final EveryoneAccess everyone;

  /// The disk is connected and the folder exists.
  final bool available;
  final List<ExternalAccess> access;

  factory ExternalFolder.fromJson(Map<String, dynamic> j) => ExternalFolder(
    id: j['id'] as int,
    name: j['name'] as String,
    path: j['path'] as String,
    everyone: EveryoneAccess.values.byName(j['everyone'] as String),
    available: j['available'] == true,
    access: [
      for (final a in j['access'] as List)
        ExternalAccess(
          userId: (a as Map)['userId'] as int,
          username: a['username'] as String,
          canEdit: a['canEdit'] == true,
        ),
    ],
  );
}

/// A subfolder (when choosing the folder to add).
class Subfolder {
  const Subfolder(this.name, this.path);

  final String name;
  final String path;
}

/// A cloud account (to choose who to share with).
class CloudUser {
  const CloudUser(this.id, this.username);

  final int id;
  final String username;
}

/// Folders that already exist on the disks, added to the cloud without copying (admin only).
class ExternalRepository {
  ExternalRepository(this._api);

  final ApiClient _api;

  Future<List<ExternalFolder>> list() async {
    final data = await _api.get('/admin/external');
    return [
      for (final f in data['folders'] as List)
        ExternalFolder.fromJson(f as Map<String, dynamic>),
    ];
  }

  /// The server's disks (to start browsing for the folder).
  Future<List<SetupDisk>> disks() async {
    final data = await _api.get('/admin/external/browse');
    return [
      for (final d in data['disks'] as List)
        SetupDisk.fromJson(d as Map<String, dynamic>),
    ];
  }

  Future<List<Subfolder>> subfolders(String path) async {
    final data = await _api.get(
      '/admin/external/browse',
      query: {'path': path},
    );
    return [
      for (final f in data['folders'] as List)
        Subfolder((f as Map)['name'] as String, f['path'] as String),
    ];
  }

  Future<ExternalFolder> create({
    required String name,
    required String path,
    EveryoneAccess everyone = EveryoneAccess.none,
  }) async {
    final data = await _api.post(
      '/admin/external',
      data: {'name': name, 'path': path, 'everyone': everyone.name},
    );
    return ExternalFolder.fromJson(data['folder'] as Map<String, dynamic>);
  }

  Future<ExternalFolder> update(
    int id, {
    String? name,
    EveryoneAccess? everyone,
  }) async {
    final data = await _api.put(
      '/admin/external/$id',
      data: {'name': ?name, 'everyone': ?everyone?.name},
    );
    return ExternalFolder.fromJson(data['folder'] as Map<String, dynamic>);
  }

  /// Removes it from the cloud (the files on disk stay).
  Future<void> remove(int id) => _api.delete('/admin/external/$id');

  /// `null` removes access; otherwise grants/changes it (view only or can edit).
  Future<ExternalFolder> setAccess(int id, int userId, bool? canEdit) async {
    final data = await _api.put(
      '/admin/external/$id/access/$userId',
      data: {'canEdit': canEdit},
    );
    return ExternalFolder.fromJson(data['folder'] as Map<String, dynamic>);
  }

  Future<List<CloudUser>> users() async {
    final data = await _api.get('/users');
    return [
      for (final u in data['users'] as List)
        CloudUser((u as Map)['id'] as int, u['username'] as String),
    ];
  }
}
