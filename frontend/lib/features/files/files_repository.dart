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

/// Operações sobre ficheiros e pastas num espaço.
class FilesRepository {
  FilesRepository(this._api, {this.shareId, this.externalId});

  final ApiClient _api;

  /// Pasta partilhada por outra pessoa (`?share=`): os caminhos são relativos a ela.
  final int? shareId;

  /// Pasta de um disco do servidor juntada pelo admin (`?external=`).
  final int? externalId;

  /// O mesmo repositório, mas a trabalhar dentro da pasta partilhada [id].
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

  /// Conteúdo de uma pasta ('' = raiz do espaço).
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

  /// Procura por nome em [path] e em todas as subpastas (sem distinguir
  /// maiúsculas nem acentos). [truncated] = há mais resultados do que os devolvidos.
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

  /// URL para ver um ficheiro (imagem, vídeo...) diretamente.
  /// Com [access] (link assinado) funciona sem o cabeçalho Authorization.
  Uri viewUrl(Space space, String path, {String? access}) => _api.uri(
    '/files/view',
    query: {..._scope(space), 'path': path, 'access': ?access},
  );

  /// URL para descarregar um ficheiro (o servidor envia-o como anexo).
  Uri downloadUrl(Space space, String path, {String? access}) => _api.uri(
    '/files/download',
    query: {..._scope(space), 'path': path, 'access': ?access},
  );

  /// Nome do ZIP: o do item, se for um só; senão "meu-cloud.zip".
  static String zipName(List<FileEntry> entries) =>
      entries.length == 1 ? '${entries.single.name}.zip' : 'meu-cloud.zip';

  /// Endereço para descarregar [paths] num ZIP (na web, com o link de [zipAccess]).
  Uri zipUrl(Space space, List<String> paths, {String? access}) => _api
      .uri('/files/zip')
      .replace(
        queryParameters: {
          for (final e in _scope(space).entries) e.key: '${e.value}',
          'paths': paths,
          'access': ?access,
        },
      );

  /// Link assinado para um ZIP destes [paths] (15 min). Necessário no browser.
  Future<String> zipAccess(Space space, List<String> paths) async {
    final data = await _api.post(
      '/files/zip-link',
      query: _scope(space),
      data: {'paths': paths},
    );
    return data['access'] as String;
  }

  /// Descarrega [paths] num ZIP para [savePath] (o tamanho total não se sabe à partida).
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

  /// Pede um link assinado (15 min, só para este ficheiro). Necessário no browser,
  /// onde o leitor de vídeo e os downloads não conseguem enviar o token no cabeçalho.
  Future<String> fileAccess(Space space, String path) async {
    final data = await _api.post(
      '/files/link',
      query: {..._scope(space), 'path': path},
    );
    return data['access'] as String;
  }

  Map<String, String> get authHeaders => _api.authHeaders;

  /// Miniaturas já pedidas (a lista é redesenhada muitas vezes: não repetir pedidos).
  /// A chave inclui a data de modificação: se o ficheiro mudar, pede-se outra.
  final _thumbnails =
      <String, Future<Uint8List?>>{}; // LinkedHashMap: mantém a ordem
  static const _maxCachedThumbnails = 500;

  /// Miniatura WebP de uma foto/vídeo, ou `null` se o servidor não a conseguir gerar.
  Future<Uint8List?> thumbnail(Space space, FileEntry entry, int size) {
    final key =
        '${space.name}|$shareId|${entry.path}|$size|${entry.modifiedAt.millisecondsSinceEpoch}';
    final cached = _thumbnails.remove(key);
    if (cached != null) {
      return _thumbnails[key] = cached; // passa para o fim (recente)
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
      _thumbnails.remove(_thumbnails.keys.first); // a mais antiga
    }
    return future;
  }

  /// Muda o nome de um ficheiro ou pasta (fica na mesma pasta).
  Future<void> rename(Space space, String path, String name) async {
    await _api.post(
      '/files/rename',
      query: _scope(space),
      data: {'path': path, 'name': name},
    );
  }

  /// Copia ou move [paths] (do espaço [from]) para a pasta [toPath] de [toSpace].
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

  /// Move vários ficheiros/pastas para o Lixo de uma vez.
  Future<void> trashMany(Space space, List<String> paths) async {
    await _api.post(
      '/files/trash',
      query: _scope(space),
      data: {'paths': paths},
    );
  }

  /// Estado (e resultado) da análise de espaço deste espaço.
  Future<AnalysisStatus> analysis(Space space) async => AnalysisStatus.fromJson(
    await _api.get('/analysis', query: _scope(space)),
  );

  /// Começa (ou recomeça) a análise de espaço.
  Future<AnalysisStatus> startAnalysis(Space space) async =>
      AnalysisStatus.fromJson(
        await _api.post('/analysis', query: _scope(space)),
      );

  /// Subpastas de [path] com o espaço de cada uma (da última análise).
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

  /// Versões anteriores de um ficheiro (da mais recente para a mais antiga).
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

  /// Volta à versão [id] (o atual também fica guardado como versão).
  Future<void> restoreVersion(Space space, String path, int id) async {
    await _api.post(
      '/versions/restore',
      query: _scope(space),
      data: {'path': path, 'id': id},
    );
  }

  /// Fotos: atualiza o índice (só o que mudou) e diz como vai.
  Future<PhotosStatus> scanPhotos(Space space) async => PhotosStatus.fromJson(
    await _api.post('/photos/scan', query: {'space': space.name}),
  );

  Future<PhotosStatus> photosStatus(Space space) async => PhotosStatus.fromJson(
    await _api.get('/photos/status', query: {'space': space.name}),
  );

  /// Fotos da mais recente para a mais antiga, aos bocados ([offset], [limit]).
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

  /// Fotos com local (para o mapa).
  Future<List<PhotoItem>> photoPlaces(Space space) async {
    final data = await _api.get('/photos/places', query: {'space': space.name});
    return [
      for (final p in data['places'] as List)
        PhotoItem.fromJson(p as Map<String, dynamic>),
    ];
  }

  /// Atualiza o índice da pesquisa dentro dos ficheiros (só lê o que mudou).
  Future<void> scanContent(Space space) async {
    await _api.post('/content/scan', query: {'space': space.name});
  }

  /// Ficheiros (PDF, Word, texto) que têm [q] lá dentro, em [path] e subpastas.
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
      query: {..._scope(space), 'path': path},
      onProgress: (received, total) {
        onBytes?.call(received, total);
        if (total > 0) onProgress?.call(received / total);
      },
    );
  }

  /// Envia ficheiros para [path] em pedaços, retomando depois de falhas de rede.
  /// É o envio que a app usa. Cada item pode ir para uma subpasta (enviar pastas).
  /// [onBytes] recebe os bytes confirmados e o total; [onFileUploaded] é chamado a
  /// cada ficheiro concluído.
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

  /// Envio retomável a usar (os testes injetam um com esperas instantâneas).
  ResumableUploader? uploader;

  /// Envia ficheiros para [path] num só pedido (multipart). [onProgress] recebe um valor de 0.0 a 1.0;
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
      query: {..._scope(space), 'path': path},
      onProgress: (sent, total) {
        onBytes?.call(sent, total);
        if (total > 0) onProgress?.call(sent / total);
      },
    );
  }
}
