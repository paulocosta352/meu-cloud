import 'package:cross_file/cross_file.dart';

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

  /// URL para ver um ficheiro (imagem, vídeo...) diretamente.
  /// Com [access] (link assinado) funciona sem o cabeçalho Authorization.
  Uri viewUrl(Space space, String path, {String? access}) => _api.uri(
    '/files/view',
    query: {'space': space.name, 'path': path, 'access': ?access},
  );

  /// URL para descarregar um ficheiro (o servidor envia-o como anexo).
  Uri downloadUrl(Space space, String path, {String? access}) => _api.uri(
    '/files/download',
    query: {'space': space.name, 'path': path, 'access': ?access},
  );

  /// Pede um link assinado (15 min, só para este ficheiro). Necessário no browser,
  /// onde o leitor de vídeo e os downloads não conseguem enviar o token no cabeçalho.
  Future<String> fileAccess(Space space, String path) async {
    final data = await _api.post(
      '/files/link',
      query: {'space': space.name, 'path': path},
    );
    return data['access'] as String;
  }

  Map<String, String> get authHeaders => _api.authHeaders;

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

  /// Descarrega o ficheiro [path] para [savePath]. [onProgress] recebe 0.0 a 1.0;
  /// [onBytes] recebe os bytes recebidos e o total (para calcular a velocidade).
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
      query: {'space': space.name, 'path': path},
      onProgress: (received, total) {
        onBytes?.call(received, total);
        if (total > 0) onProgress?.call(received / total);
      },
    );
  }

  /// Envia ficheiros para [path]. [onProgress] recebe um valor de 0.0 a 1.0;
  /// [onBytes] recebe os bytes enviados e o total (para calcular a velocidade).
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
      query: {'space': space.name, 'path': path},
      onProgress: (sent, total) {
        onBytes?.call(sent, total);
        if (total > 0) onProgress?.call(sent / total);
      },
    );
  }
}
