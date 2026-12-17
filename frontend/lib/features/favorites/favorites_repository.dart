import '../../core/api/api_client.dart';
import '../files/file_entry.dart';

/// A file or folder in a space (to open from favorites and recents).
class SpacedEntry {
  const SpacedEntry(this.space, this.entry);

  final Space space;
  final FileEntry entry;

  String get key => favoriteKey(space, entry.path);
}

String favoriteKey(Space space, String path) => '${space.name}:$path';

Space _space(Object? name) => name == 'shared' ? Space.shared : Space.personal;

/// Favorites and recents.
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

  /// The most recently modified files across both spaces, merged and sorted.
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
