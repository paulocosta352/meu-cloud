import 'dart:async';
import 'dart:math';

import 'package:cross_file/cross_file.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/platform/local_files.dart';
import 'file_entry.dart';

/// Um ficheiro a enviar e a subpasta onde fica, relativa à pasta de destino
/// (ex.: ao enviar a pasta "Fotos", `folder` é "Fotos/2024").
class UploadItem {
  const UploadItem({
    required this.name,
    required this.size,
    required this.openRead,
    this.folder = '',
    this.replace = false,
  });

  /// Ficheiro escolhido no telemóvel (ou com o seletor normal).
  static Future<UploadItem> fromXFile(XFile file) async => UploadItem(
    name: file.name,
    size: await file.length(),
    openRead: file.openRead,
  );

  /// Ficheiro escolhido ou largado no browser (com o caminho dentro da pasta).
  factory UploadItem.fromLocalFile(LocalFile file) => UploadItem(
    name: file.name,
    folder: file.folder,
    size: file.size,
    openRead: file.openRead,
  );

  final String name;

  /// Subpasta relativa à pasta de destino ('' = a própria pasta).
  final String folder;
  final int size;

  /// Lê os bytes de [start] a [end] (só esse pedaço).
  final Stream<List<int>> Function(int start, int end) openRead;

  /// Já existe um ficheiro com este nome: substituí-lo (o anterior fica como versão) em vez
  /// de ficar "nome (1)".
  final bool replace;

  UploadItem replacing() => UploadItem(
    name: name,
    size: size,
    openRead: openRead,
    folder: folder,
    replace: true,
  );

  String get relativePath => folder.isEmpty ? name : '$folder/$name';
}

/// Um ficheiro que não foi enviado e porquê (ex.: nome inválido).
class UploadFailure {
  const UploadFailure(this.path, this.message);

  final String path;
  final String message;
}

/// Resultado de um envio de vários ficheiros.
class UploadReport {
  const UploadReport({required this.uploaded, this.failures = const []});

  final int uploaded;
  final List<UploadFailure> failures;
}

/// Envia ficheiros em pedaços, retomando depois de falhas de rede.
///
/// Para cada ficheiro:
///   1. `POST /uploads` com nome, pasta e tamanho (o servidor verifica a quota já aqui);
///   2. `PATCH /uploads/:id` com cada pedaço e o byte onde começa (`Upload-Offset`);
///   3. se a rede falhar, espera um pouco (1 s, 2 s, 4 s... até 30 s), pergunta ao
///      servidor quanto chegou (`GET /uploads/:id`) e continua DAÍ — não do início.
class ResumableUploader {
  ResumableUploader(
    this._api, {
    this.maxRetries = 8,
    this.extraQuery = const {},
    Future<void> Function(Duration)? delay,
  }) : _delay = delay ?? Future<void>.delayed;

  /// Parâmetros a juntar ao criar cada envio (ex.: `share` numa pasta partilhada).
  final Map<String, dynamic> extraQuery;

  final ApiClient _api;

  /// Falhas seguidas toleradas num ficheiro antes de desistir.
  final int maxRetries;
  final Future<void> Function(Duration) _delay;

  static const _defaultChunk = 8 * 1024 * 1024;

  /// Erros que só dizem respeito a UM ficheiro (o envio continua com os outros).
  /// Os restantes (quota, rede em baixo, sessão expirada...) param tudo.
  static const _perFileErrors = {
    'INVALID_NAME',
    'INVALID_PATH',
    'FILE_TOO_LARGE',
    'NOT_A_FOLDER',
    'VALIDATION_ERROR',
  };

  /// Envia [files] (escolhidos com o seletor normal) para a pasta [folder] de [space].
  Future<UploadReport> upload({
    required Space space,
    required String folder,
    required List<XFile> files,
    void Function(int done, int total)? onBytes,
  }) async => uploadItems(
    space: space,
    folder: folder,
    items: [for (final f in files) await UploadItem.fromXFile(f)],
    onBytes: onBytes,
  );

  /// Envia [items] para [folder] de [space], cada um para a sua subpasta.
  /// [onBytes] recebe os bytes já confirmados de TODOS os ficheiros e o total;
  /// [onFileUploaded] é chamado a cada ficheiro concluído.
  Future<UploadReport> uploadItems({
    required Space space,
    required String folder,
    required List<UploadItem> items,
    void Function(int done, int total)? onBytes,
    void Function()? onFileUploaded,
  }) async {
    final total = items.fold<int>(0, (sum, item) => sum + item.size);
    final failures = <UploadFailure>[];
    var uploaded = 0;
    var before = 0;
    for (final item in items) {
      final base = before;
      try {
        await _uploadOne(
          space,
          _join(folder, item.folder),
          item,
          (sent) => onBytes?.call(base + sent, total),
        );
        uploaded++;
        onFileUploaded?.call();
      } on ApiException catch (e) {
        if (!_perFileErrors.contains(e.code)) rethrow;
        failures.add(UploadFailure(item.relativePath, e.message));
      }
      before += item.size;
    }
    return UploadReport(uploaded: uploaded, failures: failures);
  }

  static String _join(String a, String b) =>
      a.isEmpty ? b : (b.isEmpty ? a : '$a/$b');

  Future<void> _uploadOne(
    Space space,
    String folder,
    UploadItem item,
    void Function(int sent) progress,
  ) => uploadFile(space: space, folder: folder, item: item, onBytes: progress);

  /// Envia UM ficheiro para [folder] de [space].
  ///
  /// Com [resumeId] (um envio começado antes, ex.: a app foi fechada a meio), pergunta
  /// ao servidor quanto já chegou e continua daí. Se o servidor já não o conhecer
  /// (expirou, ou é de outro ficheiro), começa um envio novo.
  /// [onCreated] recebe o id do envio assim que ele existe, para quem o quiser guardar
  /// e retomar mais tarde. [onBytes] recebe os bytes deste ficheiro já enviados.
  /// Com [cancelOnGiveUp] a `false`, desistir por falta de rede NÃO cancela o envio no
  /// servidor (quem guardou o id continua-o mais tarde; ao fim de 24 h expira).
  Future<void> uploadFile({
    required Space space,
    required String folder,
    required UploadItem item,
    String? resumeId,
    FutureOr<void> Function(String id)? onCreated,
    void Function(int sent)? onBytes,
    bool cancelOnGiveUp = true,
  }) async {
    String? id;
    var offset = 0;
    var chunk = _defaultChunk;
    if (resumeId != null) {
      try {
        final status = await _api.get('/uploads/$resumeId');
        if ((status['size'] as int?) == item.size) {
          id = resumeId;
          offset = status['offset'] as int;
          chunk = (status['chunkSize'] as int?) ?? chunk;
        } else {
          // O ficheiro mudou desde então: o envio antigo já não serve.
          await _api
              .delete('/uploads/$resumeId')
              .catchError((_) => <String, dynamic>{});
        }
      } on ApiException catch (e) {
        if (e.code != 'UPLOAD_NOT_FOUND') rethrow;
      }
    }
    if (id == null) {
      final created = await _api.post(
        '/uploads',
        query: {'space': space.name, ...extraQuery},
        data: {
          'path': folder,
          'name': item.name,
          'size': item.size,
          if (item.replace) 'replace': true,
        },
      );
      id = created['id'] as String;
      chunk = (created['chunkSize'] as int?) ?? _defaultChunk;
      await onCreated?.call(id);
    }
    if (offset > 0) onBytes?.call(offset); // ao retomar, já ia aqui
    await _sendFrom(
      id,
      item,
      offset,
      chunk,
      (sent) => onBytes?.call(sent),
      cancelOnGiveUp: cancelOnGiveUp,
    );
  }

  /// Envia os pedaços de [item] a partir de [offset] até o servidor dizer que acabou.
  Future<void> _sendFrom(
    String id,
    UploadItem item,
    int offset,
    int chunk,
    void Function(int sent) progress, {
    required bool cancelOnGiveUp,
  }) async {
    var failures = 0;
    while (true) {
      try {
        final end = min(offset + chunk, item.size);
        final start = offset;
        final result = await _api.patchChunk(
          '/uploads/$id',
          offset: start,
          length: end - start,
          data: item.openRead(start, end),
          onSendProgress: (sent, _) => progress(start + sent),
        );
        offset = result['offset'] as int;
        progress(offset);
        failures = 0;
        if (result['done'] == true) return;
      } on ApiException catch (e) {
        final retryable = _retryable(e);
        if (!retryable || ++failures > maxRetries) {
          // Erro definitivo (ex.: quota), ou demasiadas falhas de rede seguidas.
          if (retryable && !cancelOnGiveUp) {
            rethrow; // o envio fica no servidor, para continuar depois
          }
          // O servidor esquece o envio.
          await _api
              .delete('/uploads/$id')
              .catchError((_) => <String, dynamic>{});
          rethrow;
        }
        await _delay(backoff(failures));
        try {
          final status = await _api.get('/uploads/$id');
          offset = status['offset'] as int;
        } on ApiException catch (e2) {
          if (!_retryable(e2)) rethrow;
          // A rede continua em baixo: a próxima volta do ciclo tenta outra vez.
        }
      }
    }
  }

  /// Vale a pena tentar outra vez: sem rede, servidor com problemas, ou o servidor
  /// tem outro offset (pergunta-se quanto chegou e continua-se).
  static bool _retryable(ApiException e) =>
      e.code == 'NETWORK_ERROR' ||
      e.code == 'UPLOAD_CONFLICT' ||
      (e.statusCode ?? 0) >= 500;

  /// 1 s, 2 s, 4 s, 8 s, 16 s, depois 30 s.
  static Duration backoff(int failures) =>
      Duration(seconds: min(30, 1 << (failures - 1)));
}
