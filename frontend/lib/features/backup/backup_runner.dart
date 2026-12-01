import 'dart:async';
import 'dart:io';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../l10n/l10n.dart';
import '../files/file_entry.dart';
import '../files/resumable_uploader.dart';
import 'backup_settings.dart';
import 'backup_store.dart';
import 'media_library.dart';
import '../../core/errors/friendly_error.dart';

/// Como acabou uma execução do backup.
enum BackupOutcome {
  /// Tudo copiado.
  complete,

  /// Parou antes do fim (limite de tempo em segundo plano); continua na próxima.
  partial,

  /// Não correu: desligado, outro já estava a correr, ou à espera de Wi-Fi.
  skipped,

  /// Parou com um erro (sem rede, sem espaço, sessão expirada...).
  failed,
}

/// Faz UMA passagem do backup: vê que fotos ainda não foram copiadas e envia-as.
///
/// Corre igual na app aberta e no processo em segundo plano. Passos:
///   1. fica com o trinco (se outro já está a fazer o backup, desiste);
///   2. confirma a conta (`/auth/me`): se for outra, não envia nada;
///   3. confirma a rede (só Wi-Fi, se for essa a opção) e o acesso às fotos;
///   4. para cada foto por copiar, da mais recente para a mais antiga:
///      - se já existir no servidor com o mesmo nome e tamanho, só a marca como feita
///        (ex.: a app foi reinstalada e perdeu a lista do que já tinha copiado);
///      - se tiver um envio a meio, continua-o; senão, começa um;
///      - guarda o id do envio ANTES de enviar, para poder continuar se a app fechar.
class BackupRunner {
  BackupRunner({
    required ApiClient api,
    required this.store,
    required this.library,
    required this.network,
    ResumableUploader? uploader,
    DateTime Function()? now,
    this.timeLimit,
    this.heartbeat = const Duration(seconds: 30),
  }) : _api = api,
       _uploader = uploader ?? ResumableUploader(api),
       _now = now ?? DateTime.now;

  final ApiClient _api;
  final BackupStore store;
  final MediaLibrary library;
  final NetworkInfo network;
  final ResumableUploader _uploader;
  final DateTime Function() _now;

  /// Tempo máximo de uma execução. O Android dá cerca de 10 minutos a uma tarefa em
  /// segundo plano; parar antes deixa tudo arrumado para a próxima continuar.
  final Duration? timeLimit;

  /// De quanto em quanto tempo se dá sinal de vida no trinco.
  final Duration heartbeat;

  /// Erros que só afetam uma foto: regista-se e passa-se à seguinte.
  static const _perFileErrors = {
    'INVALID_NAME',
    'INVALID_PATH',
    'FILE_TOO_LARGE',
    'VALIDATION_ERROR',
  };

  static const _maxFailuresShown = 20;

  late BackupStatus _status;

  Future<BackupOutcome> run() async {
    final settings = await store.readSettings();
    if (!settings.enabled) return BackupOutcome.skipped;
    if (!await store.tryLock()) return BackupOutcome.skipped;

    final beat = Timer.periodic(heartbeat, (_) => store.touchLock());
    try {
      _status = (await store.readStatus()).copyWith(
        lastRunAt: _now(),
        clearMessage: true,
        clearCurrent: true,
      );
      return await _run(settings);
    } on Object catch (e) {
      // Erro inesperado (ex.: a galeria do Android falhou): fica registado no ecrã.
      return await _stop(
        BackupPhase.error,
        strings.backupUnexpected(friendlyError(e)),
      );
    } finally {
      beat.cancel();
      await store.unlock();
    }
  }

  Future<BackupOutcome> _run(BackupSettings settings) async {
    final started = _now();

    // A conta: o token tem de ser da mesma pessoa que ligou o backup.
    try {
      final me = await _api.get('/auth/me');
      final user = me['user'] as Map<String, dynamic>;
      if ('${settings.serverUrl}#${user['id']}' != settings.owner) {
        return await _stop(
          BackupPhase.sessionExpired,
          strings.backupOtherAccount,
        );
      }
    } on ApiException catch (e) {
      return await _stopFor(e);
    }
    await store.resetIfOwnerChanged(settings.owner);

    final wait = await _networkWait(settings);
    if (wait != null) return wait;

    if (await library.access() == MediaAccess.denied) {
      return _stop(BackupPhase.noPermission, strings.backupNoAccessDot);
    }

    final done = await store.readDone();
    final pending = await store.readPending();
    final seen = <String>{};
    final todo = [
      for (final a in await library.assets(
        settings.albumIds,
        includeVideos: settings.includeVideos,
      ))
        if (!done.contains(a.id) && seen.add(a.id)) a,
    ];

    final failures = <String>[];
    var copied = 0;
    await _save(
      _status.copyWith(
        phase: BackupPhase.running,
        total: todo.length,
        done: 0,
        remaining: todo.length,
        failures: const [],
      ),
    );

    // Ficheiros que já estão em cada pasta do servidor (nome -> tamanho).
    final folders = <String, Map<String, int>>{};

    for (final asset in todo) {
      final limit = timeLimit;
      if (limit != null && _now().difference(started) >= limit) {
        return _finish(BackupOutcome.partial, todo.length - copied, failures);
      }
      final wait = await _networkWait(settings);
      if (wait != null) return wait;

      try {
        final file = await asset.open();
        if (file == null) {
          _addFailure(failures, strings.backupGone(asset.name));
          continue;
        }
        final folder = BackupSettings.folderFor(asset.createdAt);
        final existing = folders[folder] ??= await _listFolder(folder);

        if (existing[asset.name] != file.size) {
          await _save(
            _status.copyWith(
              currentName: asset.name,
              currentSent: 0,
              currentSize: file.size,
            ),
          );
          var lastSave = _now();
          final resume = pending[asset.id];
          await _uploader.uploadFile(
            space: Space.personal,
            folder: folder,
            item: UploadItem(
              name: asset.name,
              size: file.size,
              openRead: file.openRead,
            ),
            resumeId: resume?.size == file.size ? resume?.uploadId : null,
            cancelOnGiveUp: false,
            onCreated: (id) async {
              pending[asset.id] = PendingUpload(uploadId: id, size: file.size);
              await store.writePending(pending);
            },
            onBytes: (sent) {
              // Não escreve o estado a cada pedaço: no máximo uma vez por segundo.
              if (_now().difference(lastSave) < const Duration(seconds: 1)) {
                return;
              }
              lastSave = _now();
              _save(_status.copyWith(currentSent: sent));
            },
          );
          existing[asset.name] = file.size;
        }

        await store.addDone(asset.id);
        if (pending.remove(asset.id) != null) {
          await store.writePending(pending);
        }
        copied++;
        await _save(
          _status.copyWith(
            done: copied,
            remaining: todo.length - copied,
            clearCurrent: true,
            currentSent: 0,
            currentSize: 0,
          ),
        );
      } on ApiException catch (e) {
        if (!_perFileErrors.contains(e.code)) return _stopFor(e);
        _addFailure(failures, strings.backupFileError(asset.name, e.message));
      } on FileSystemException catch (e) {
        _addFailure(
          failures,
          strings.backupCantRead(asset.name, friendlyError(e)),
        );
      }
    }
    return _finish(
      failures.isEmpty ? BackupOutcome.complete : BackupOutcome.partial,
      todo.length - copied,
      failures,
    );
  }

  /// Se não é altura de enviar (sem rede, ou só Wi-Fi e está em dados), pára.
  Future<BackupOutcome?> _networkWait(BackupSettings settings) async {
    final kind = await network.current();
    if (kind == NetworkKind.none) {
      return _stop(BackupPhase.waitingNetwork, null, BackupOutcome.skipped);
    }
    if (kind == NetworkKind.mobile && !settings.allowMobileData) {
      return _stop(BackupPhase.waitingWifi, null, BackupOutcome.skipped);
    }
    return null;
  }

  Future<Map<String, int>> _listFolder(String folder) async {
    try {
      final data = await _api.get(
        '/files',
        query: {'space': Space.personal.name, 'path': folder},
      );
      return {
        for (final e in data['entries'] as List)
          if ((e as Map)['type'] == 'file')
            e['name'] as String: e['size'] as int,
      };
    } on ApiException catch (e) {
      if (e.code == 'FILE_NOT_FOUND') return {}; // a pasta ainda não existe
      rethrow;
    }
  }

  void _addFailure(List<String> failures, String text) {
    if (failures.length < _maxFailuresShown) failures.add(text);
  }

  Future<BackupOutcome> _finish(
    BackupOutcome outcome,
    int remaining,
    List<String> failures,
  ) async {
    await _save(
      _status.copyWith(
        phase: BackupPhase.idle,
        remaining: remaining,
        failures: failures,
        clearCurrent: true,
        currentSent: 0,
        currentSize: 0,
        lastCompleteAt: remaining == 0 ? _now() : null,
      ),
    );
    return outcome;
  }

  Future<BackupOutcome> _stopFor(ApiException e) => switch (e) {
    ApiException(statusCode: 401) => _stop(
      BackupPhase.sessionExpired,
      strings.backupSessionExpiredLong,
    ),
    ApiException(code: 'NETWORK_ERROR') => _stop(
      BackupPhase.waitingNetwork,
      strings.backupNoServerLong,
    ),
    _ => _stop(BackupPhase.error, e.message),
  };

  Future<BackupOutcome> _stop(
    BackupPhase phase,
    String? message, [
    BackupOutcome outcome = BackupOutcome.failed,
  ]) async {
    await _save(
      _status.copyWith(
        phase: phase,
        message: message,
        clearMessage: message == null,
        clearCurrent: true,
        currentSent: 0,
        currentSize: 0,
      ),
    );
    return outcome;
  }

  Future<void> _save(BackupStatus status) {
    _status = status;
    return store.writeStatus(status);
  }
}
