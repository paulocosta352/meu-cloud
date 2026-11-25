import 'dart:math';

import 'package:cross_file/cross_file.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import 'file_entry.dart';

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
    Future<void> Function(Duration)? delay,
  }) : _delay = delay ?? Future<void>.delayed;

  final ApiClient _api;

  /// Falhas seguidas toleradas num ficheiro antes de desistir.
  final int maxRetries;
  final Future<void> Function(Duration) _delay;

  static const _defaultChunk = 8 * 1024 * 1024;

  /// Envia [files] para a pasta [folder] de [space]. [onBytes] recebe os bytes já
  /// confirmados de TODOS os ficheiros e o total.
  Future<void> upload({
    required Space space,
    required String folder,
    required List<XFile> files,
    void Function(int done, int total)? onBytes,
  }) async {
    final sizes = [for (final f in files) await f.length()];
    final total = sizes.fold<int>(0, (a, b) => a + b);
    var before = 0;
    for (var i = 0; i < files.length; i++) {
      final base = before;
      await _uploadOne(
        space,
        folder,
        files[i],
        sizes[i],
        (sent) => onBytes?.call(base + sent, total),
      );
      before += sizes[i];
    }
  }

  Future<void> _uploadOne(
    Space space,
    String folder,
    XFile file,
    int size,
    void Function(int sent) progress,
  ) async {
    final created = await _api.post(
      '/uploads',
      query: {'space': space.name},
      data: {'path': folder, 'name': file.name, 'size': size},
    );
    final id = created['id'] as String;
    final chunk = (created['chunkSize'] as int?) ?? _defaultChunk;

    var offset = 0;
    var failures = 0;
    while (true) {
      try {
        final end = min(offset + chunk, size);
        final start = offset;
        final result = await _api.patchChunk(
          '/uploads/$id',
          offset: start,
          length: end - start,
          data: file.openRead(start, end),
          onSendProgress: (sent, _) => progress(start + sent),
        );
        offset = result['offset'] as int;
        progress(offset);
        failures = 0;
        if (result['done'] == true) return;
      } on ApiException catch (e) {
        if (!_retryable(e) || ++failures > maxRetries) {
          // Erro definitivo (ex.: quota): o servidor esquece o envio.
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
