import 'package:cross_file/cross_file.dart';

import '../../core/api/api_client.dart';
import '../files/file_entry.dart';

/// A file request, as its owner sees it.
class FileRequest {
  const FileRequest({
    required this.id,
    required this.token,
    required this.space,
    required this.path,
    required this.title,
    required this.hasPassword,
    this.expiresAt,
  });

  final int id;
  final String token;
  final Space space;

  /// Folder where the files go ('' = space root).
  final String path;
  final String title;
  final bool hasPassword;
  final DateTime? expiresAt;

  bool isExpired(DateTime now) => expiresAt != null && !expiresAt!.isAfter(now);

  factory FileRequest.fromJson(Map<String, dynamic> j) => FileRequest(
    id: j['id'] as int,
    token: j['token'] as String,
    space: j['space'] == 'shared' ? Space.shared : Space.personal,
    path: j['path'] as String,
    title: j['title'] as String,
    hasPassword: j['hasPassword'] == true,
    expiresAt: j['expiresAt'] == null
        ? null
        : DateTime.parse(j['expiresAt'] as String),
  );
}

/// File requests: a link for someone without an account to upload files to a folder.
class FileRequestsRepository {
  FileRequestsRepository(this._api);

  final ApiClient _api;

  /// The URL to send to whoever will upload the files (the server's own web page).
  String urlOf(FileRequest r) => '${_api.shareBaseUrl}/r/${r.token}';

  Future<FileRequest> create({
    required Space space,
    required String path,
    required String title,
    required int? expiresInDays,
    String? password,
  }) async {
    final data = await _api.post(
      '/file-requests',
      query: {'space': space.name},
      data: {
        'path': path,
        'title': title,
        'expiresInDays': expiresInDays,
        if (password != null && password.trim().isNotEmpty)
          'password': password,
      },
    );
    return FileRequest.fromJson(data['request'] as Map<String, dynamic>);
  }

  Future<List<FileRequest>> mine() async {
    final data = await _api.get('/file-requests');
    return [
      for (final r in data['requests'] as List)
        FileRequest.fromJson(r as Map<String, dynamic>),
    ];
  }

  Future<void> revoke(int id) => _api.delete('/file-requests/$id');
}

/// What someone opening the request link sees.
class PublicRequestInfo {
  const PublicRequestInfo({
    required this.title,
    required this.owner,
    required this.needsPassword,
  });

  final String title;
  final String owner;
  final bool needsPassword;

  factory PublicRequestInfo.fromJson(Map<String, dynamic> j) =>
      PublicRequestInfo(
        title: j['title'] as String? ?? '',
        owner: j['owner'] as String? ?? '',
        needsPassword: j['needsPassword'] == true,
      );
}

/// Public request page: view the title, unlock and upload (no account).
class PublicRequestClient {
  PublicRequestClient(this._api, this.token);

  final ApiClient _api;
  final String token;

  /// Access granted by the password (protected requests).
  String? access;

  Future<PublicRequestInfo> info() async => PublicRequestInfo.fromJson(
    await _api.get('/public/requests/$token', query: {'access': ?access}),
  );

  Future<void> unlock(String password) async {
    final data = await _api.post(
      '/public/requests/$token/unlock',
      data: {'password': password},
    );
    access = data['access'] as String;
  }

  /// Uploads [files]. With [from], they go into a subfolder with that name. Returns the received names.
  Future<List<String>> upload(
    List<XFile> files, {
    String? from,
    void Function(int sent, int total)? onProgress,
  }) async {
    final data = await _api.upload(
      '/public/requests/$token/upload',
      files: files,
      query: {
        'access': ?access,
        if (from != null && from.trim().isNotEmpty) 'from': from.trim(),
      },
      onProgress: onProgress,
    );
    return [for (final n in data['received'] as List) n as String];
  }
}
