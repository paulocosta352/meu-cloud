import '../../core/api/api_client.dart';
import '../files/file_entry.dart';

/// An item in the Trash (mirrors the API).
class TrashItem {
  const TrashItem({
    required this.id,
    required this.name,
    required this.originalPath,
    required this.isFolder,
    required this.size,
    required this.files,
    required this.deletedAt,
    required this.expiresAt,
  });

  final int id;
  final String name;
  final String originalPath;
  final bool isFolder;
  final int size;
  final int files;
  final DateTime deletedAt;
  final DateTime expiresAt;

  /// Folder it was in ("" = root).
  String get originalFolder {
    final i = originalPath.lastIndexOf('/');
    return i < 0 ? '' : originalPath.substring(0, i);
  }

  /// Time left before permanent deletion (never negative).
  Duration timeLeft(DateTime now) {
    final left = expiresAt.difference(now);
    return left.isNegative ? Duration.zero : left;
  }

  factory TrashItem.fromJson(Map<String, dynamic> json) => TrashItem(
    id: json['id'] as int,
    name: json['name'] as String,
    originalPath: json['originalPath'] as String,
    isFolder: json['type'] == 'folder',
    size: json['size'] as int,
    files: json['files'] as int,
    deletedAt: DateTime.parse(json['deletedAt'] as String),
    expiresAt: DateTime.parse(json['expiresAt'] as String),
  );
}

/// Trash contents and the deadline before items are permanently removed.
class TrashListing {
  const TrashListing(this.items, this.retentionHours);

  final List<TrashItem> items;

  /// Hours in the Trash before deletion (null = older server, didn't say).
  final int? retentionHours;
}

/// A space's Trash: list, restore, delete permanently and empty.
class TrashRepository {
  TrashRepository(this._api);

  final ApiClient _api;

  Future<TrashListing> list(Space space) async {
    final data = await _api.get('/trash', query: {'space': space.name});
    return TrashListing(
      (data['items'] as List<dynamic>)
          .map((e) => TrashItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      (data['retentionHours'] as num?)?.toInt(),
    );
  }

  /// Returns items to their original location. Returns the paths where they ended up.
  Future<List<String>> restore(Space space, List<int> ids) async {
    final data = await _api.post(
      '/trash/restore',
      query: {'space': space.name},
      data: {'ids': ids},
    );
    return (data['restored'] as List<dynamic>)
        .map((e) => (e as Map<String, dynamic>)['path'] as String)
        .toList();
  }

  Future<void> deletePermanently(Space space, List<int> ids) async {
    await _api.post(
      '/trash/delete',
      query: {'space': space.name},
      data: {'ids': ids},
    );
  }

  Future<void> empty(Space space) async {
    await _api.delete('/trash', query: {'space': space.name});
  }
}
