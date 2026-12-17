import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../analysis/analysis_models.dart';
import '../photos/photo_models.dart';
import 'content_results.dart';
import '../versions/versions_screen.dart';
import 'file_entry.dart';
import 'resumable_uploader.dart';

/// File and folder operations within a space.
class FilesRepository {
  FilesRepository(this._api, {this.shareId, this.externalId});

  final ApiClient _api;

  /// Folder shared by someone else (`?share=`): paths are relative to it.
  final int? shareId;

  /// Server disk folder added by the admin (`?external=`).
  final int? externalId;

  /// The same repository, but working inside shared folder [id].
  FilesRepository forShare(int id, {bool disk = false}) => FilesRepository(
    _api,
    shareId: disk ? null : id,
    externalId: disk ? id : null,
  )..uploader = uploader;

  Map<String, dynamic> _scope(Space space) => {
    'space': space.name,
    'share': ?shareId?.toString(),
    'external': ?externalId?.toString(),
  };

  /// Folder contents ('' = space root).
  Future<List<FileEntry>> list(Space space, String path) async {
    final data = await _api.get(
      '/files',
      query: {..._scope(space), 'path': path},
    );
    final entries = data['entries'] as List<dynamic>;
    return entries
        .map((e) => FileEntry.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Searches by name in [path] and all subfolders (case- and
  /// accent-insensitive). [truncated] = there are more results than returned.
  Future<({List<FileEntry> entries, bool truncated})> search(
    Space space,
    String path,
    String query,
  ) async {
    final data = await _api.get(
      '/files/search',
      query: {..._scope(space), 'path': path, 'q': query},
    );
    final entries = (data['entries'] as List<dynamic>)
        .map((e) => FileEntry.fromJson(e as Map<String, dynamic>))
        .toList();
    return (entries: entries, truncated: data['truncated'] == true);
  }

  /// URL to view a file (image, video...) directly.
  /// With [access] (signed link) it works without the Authorization header.
  Uri viewUrl(Space space, String path, {String? access}) => _api.uri(
    '/files/view',
    query: {..._scope(space), 'path': path, 'access': ?access},
  );

  /// URL to download a file (the server sends it as an attachment).
  Uri downloadUrl(Space space, String path, {String? access}) => _api.uri(
    '/files/download',
    query: {..._scope(space), 'path': path, 'access': ?access},
  );

  /// ZIP name: the item's name if there is only one; otherwise "meu-cloud.zip".
  static String zipName(List<FileEntry> entries) =>
      entries.length == 1 ? '${entries.single.name}.zip' : 'meu-cloud.zip';

  /// URL to download [paths] as a ZIP (on the web, with the [zipAccess] link).
  Uri zipUrl(Space space, List<String> paths, {String? access}) => _api
      .uri('/files/zip')
      .replace(
        queryParameters: {
          for (final e in _scope(space).entries) e.key: '${e.value}',
          'paths': paths,
          'access': ?access,
        },
      );

  /// Signed link for a ZIP of these [paths] (15 min). Required in the browser.
  Future<String> zipAccess(Space space, List<String> paths) async {
    final data = await _api.post(
      '/files/zip-link',
      query: _scope(space),
      data: {'paths': paths},
    );
    return data['access'] as String;
  }

  /// Downloads [paths] as a ZIP to [savePath] (the total size isn't known up front).
  Future<void> downloadZip({
    required Space space,
    required List<String> paths,
    required String savePath,
    void Function(int done, int total)? onBytes,
  }) => _api.download(
    '/files/zip',
    savePath: savePath,
    query: {..._scope(space), 'paths': paths},
    onProgress: (received, total) => onBytes?.call(received, total),
  );

  /// Requests a signed link (15 min, for this file only). Required in the browser,
  /// where the video player and downloads can't send the token in a header.
  Future<String> fileAccess(Space space, String path) async {
    final data = await _api.post(
      '/files/link',
      query: {..._scope(space), 'path': path},
    );
    return data['access'] as String;
  }

  Map<String, String> get authHeaders => _api.authHeaders;

  /// Thumbnails already requested (the list is rebuilt often: don't repeat requests).
  /// The key includes the modification time: if the file changes, a new one is fetched.
  final _thumbnails =
      <String, Future<Uint8List?>>{}; // LinkedHashMap: keeps insertion order
  static const _maxCachedThumbnails = 500;

  /// WebP thumbnail of a photo/video, or `null` if the server can't generate it.
  Future<Uint8List?> thumbnail(Space space, FileEntry entry, int size) {
    final key =
        '${space.name}|$shareId|${entry.path}|$size|${entry.modifiedAt.millisecondsSinceEpoch}';
    final cached = _thumbnails.remove(key);
    if (cached != null) {
      return _thumbnails[key] = cached; // moves to the end (most recent)
    }
    final future = _api
        .getBytes(
          '/files/thumbnail',
          query: {..._scope(space), 'path': entry.path, 'size': '$size'},
        )
        .then<Uint8List?>((bytes) => bytes)
        .catchError((Object _) => null, test: (e) => e is ApiException);
    _thumbnails[key] = future;
    if (_thumbnails.length > _maxCachedThumbnails) {
      _thumbnails.remove(_thumbnails.keys.first); // the oldest
    }
    return future;
  }

  /// Renames a file or folder (stays in the same folder).
  Future<void> rename(Space space, String path, String name) async {
    await _api.post(
      '/files/rename',
      query: _scope(space),
      data: {'path': path, 'name': name},
    );
  }

  /// Copies or moves [paths] (from space [from]) to folder [toPath] in [toSpace].
  Future<void> transfer({
    required bool move,
    required Space from,
    required List<String> paths,
    required Space toSpace,
    required String toPath,
  }) async {
    await _api.post(
      move ? '/files/move' : '/files/copy',
      query: {'space': from.name},
      data: {
        'paths': paths,
        'to': {'space': toSpace.name, 'path': toPath},
      },
    );
  }

  /// Moves several files/folders to the Trash at once.
  Future<void> trashMany(Space space, List<String> paths) async {
    await _api.post(
      '/files/trash',
      query: _scope(space),
      data: {'paths': paths},
    );
  }

  /// State (and result) of this space's space analysis.
  Future<AnalysisStatus> analysis(Space space) async => AnalysisStatus.fromJson(
    await _api.get('/analysis', query: _scope(space)),
  );

  /// Starts (or restarts) the space analysis.
  Future<AnalysisStatus> startAnalysis(Space space) async =>
      AnalysisStatus.fromJson(
        await _api.post('/analysis', query: _scope(space)),
      );

  /// Subfolders of [path] with the space each takes (from the last analysis).
  Future<List<FolderUsage>> analysisFolders(Space space, String path) async {
    final data = await _api.get(
      '/analysis/folders',
      query: {..._scope(space), 'path': path},
    );
    return [
      for (final f in data['folders'] as List)
        FolderUsage(
          (f as Map)['path'] as String,
          (f['bytes'] as num).toInt(),
          (f['files'] as num).toInt(),
        ),
    ];
  }

  /// Previous versions of a file (newest to oldest).
  Future<List<FileVersion>> versions(Space space, String path) async {
    final data = await _api.get(
      '/versions',
      query: {..._scope(space), 'path': path},
    );
    return [
      for (final v in data['versions'] as List)
        FileVersion.fromJson(v as Map<String, dynamic>),
    ];
  }

  /// Restores version [id] (the current one is also kept as a version).
  Future<void> restoreVersion(Space space, String path, int id) async {
    await _api.post(
      '/versions/restore',
      query: _scope(space),
      data: {'path': path, 'id': id},
    );
  }

  /// Photos: updates the index (only what changed) and reports progress.
  Future<PhotosStatus> scanPhotos(Space space) async => PhotosStatus.fromJson(
    await _api.post('/photos/scan', query: {'space': space.name}),
  );

  Future<PhotosStatus> photosStatus(Space space) async => PhotosStatus.fromJson(
    await _api.get('/photos/status', query: {'space': space.name}),
  );

  /// Photos newest to oldest, paginated ([offset], [limit]).
  Future<({List<PhotoItem> items, int total})> photos(
    Space space, {
    int offset = 0,
    int limit = 200,
  }) async {
    final data = await _api.get(
      '/photos',
      query: {'space': space.name, 'offset': '$offset', 'limit': '$limit'},
    );
    return (
      items: [
        for (final p in data['items'] as List)
          PhotoItem.fromJson(p as Map<String, dynamic>),
      ],
      total: (data['total'] as num).toInt(),
    );
  }

  /// Photos with a location (for the map).
  Future<List<PhotoItem>> photoPlaces(Space space) async {
    final data = await _api.get('/photos/places', query: {'space': space.name});
    return [
      for (final p in data['places'] as List)
        PhotoItem.fromJson(p as Map<String, dynamic>),
    ];
  }

  /// Updates the full-text search index (only reads what changed).
  Future<void> scanContent(Space space) async {
    await _api.post('/content/scan', query: {'space': space.name});
  }

  /// Files (PDF, Word, text) containing [q], in [path] and subfolders.
  Future<List<ContentHit>> searchContent(
    Space space,
    String q,
    String path,
  ) async {
    final data = await _api.get(
      '/content/search',
      query: {'space': space.name, 'q': q, 'path': path},
    );
    return [
      for (final h in data['results'] as List)
        ContentHit.fromJson(h as Map<String, dynamic>),
    ];
  }

  Future<void> delete(Space space, String path) =>
      _api.delete('/files', query: {..._scope(space), 'path': path});

  Future<void> createFolder({
    required Space space,
    required String path,
    required String name,
  }) async {
    await _api.post(
      '/files/folders',
      query: _scope(space),
      data: {'path': path, 'name': name},
    );
  }

  /// Downloads file [path] to [savePath]. [onProgress] receives 0.0 to 1.0;
  /// [onBytes] receives the bytes received and the total (to compute speed).
  Future<void> download({
    required Space space,
    required String path,
    required String savePath,
    void Function(double progress)? onProgress,
    void Function(int done, int total)? onBytes,
  }) async {
    await _api.download(
      '/files/download',
      savePath: savePath,
      query: {..._scope(space), 'path': path},
      onProgress: (received, total) {
        onBytes?.call(received, total);
        if (total > 0) onProgress?.call(received / total);
      },
    );
  }

  /// Uploads files to [path] in chunks, resuming after network failures.
  /// This is the upload the app uses. Each item may go to a subfolder (folder uploads).
  /// [onBytes] receives the confirmed bytes and the total; [onFileUploaded] is called for
  /// each completed file.
  Future<UploadReport> uploadItems({
    required Space space,
    required String path,
    required List<UploadItem> items,
    void Function(int done, int total)? onBytes,
    void Function()? onFileUploaded,
  }) =>
      (uploader ??
              ResumableUploader(
                _api,
                extraQuery: _scope(Space.personal)..remove('space'),
              ))
          .uploadItems(
            space: space,
            folder: path,
            items: items,
            onBytes: onBytes,
            onFileUploaded: onFileUploaded,
          );

  /// Resumable uploader to use (tests inject one with instant delays).
  ResumableUploader? uploader;

  /// Uploads files to [path] in a single request (multipart). [onProgress] receives a value from 0.0 to 1.0;
  /// [onBytes] receives the bytes sent and the total (to compute speed).
  Future<void> upload({
    required Space space,
    required String path,
    required List<XFile> files,
    void Function(double progress)? onProgress,
    void Function(int done, int total)? onBytes,
  }) async {
    await _api.upload(
      '/files/upload',
      files: files,
      query: {..._scope(space), 'path': path},
      onProgress: (sent, total) {
        onBytes?.call(sent, total);
        if (total > 0) onProgress?.call(sent / total);
      },
    );
  }
}
