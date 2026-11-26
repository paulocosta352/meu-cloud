import '../../core/api/api_client.dart';
import '../files/file_entry.dart';

/// Um ficheiro ou pasta num espaço (para abrir a partir dos favoritos e recentes).
class SpacedEntry {
  const SpacedEntry(this.space, this.entry);

  final Space space;
  final FileEntry entry;

  String get key => favoriteKey(space, entry.path);
}

String favoriteKey(Space space, String path) => '${space.name}:$path';

Space _space(Object? name) => name == 'shared' ? Space.shared : Space.personal;

/// Favoritos e recentes.
class FavoritesRepository {
  FavoritesRepository(this._api);

  final ApiClient _api;

  Future<List<SpacedEntry>> favorites() async {
    final data = await _api.get('/favorites');
    return [
      for (final f in data['favorites'] as List)
        SpacedEntry(
          _space((f as Map)['space']),
          FileEntry.fromJson(f['entry'] as Map<String, dynamic>),
        ),
    ];
  }

  Future<void> add(Space space, String path) =>
      _api.post('/favorites', query: {'space': space.name, 'path': path});

  Future<void> remove(Space space, String path) =>
      _api.delete('/favorites', query: {'space': space.name, 'path': path});

  /// Os ficheiros mudados há menos tempo nos dois espaços, juntos e ordenados.
  Future<List<SpacedEntry>> recent() async {
    final results = await Future.wait([
      for (final space in Space.values)
        _api
            .get('/files/recent', query: {'space': space.name})
            .then(
              (data) => [
                for (final e in data['entries'] as List)
                  SpacedEntry(
                    space,
                    FileEntry.fromJson(e as Map<String, dynamic>),
                  ),
              ],
            ),
    ]);
    return results.expand((l) => l).toList()
      ..sort((a, b) => b.entry.modifiedAt.compareTo(a.entry.modifiedAt));
  }
}
