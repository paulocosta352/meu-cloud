import '../../core/api/api_client.dart';
import 'file_entry.dart';

/// Operações sobre ficheiros e pastas num espaço.
class FilesRepository {
  FilesRepository(this._api);

  final ApiClient _api;

  /// Conteúdo de uma pasta ('' = raiz do espaço).
  Future<List<FileEntry>> list(Space space, String path) async {
    final data = await _api.get(
      '/files',
      query: {'space': space.name, 'path': path},
    );
    final entries = data['entries'] as List<dynamic>;
    return entries
        .map((e) => FileEntry.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> delete(Space space, String path) =>
      _api.delete('/files', query: {'space': space.name, 'path': path});

  Future<void> createFolder({
    required Space space,
    required String path,
    required String name,
  }) async {
    await _api.post(
      '/files/folders',
      query: {'space': space.name},
      data: {'path': path, 'name': name},
    );
  }
}
