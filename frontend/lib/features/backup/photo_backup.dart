import 'dart:async';

import '../../core/api/api_client.dart';
import '../auth/auth_repository.dart';
import 'backup_runner.dart';
import 'backup_settings.dart';
import 'backup_store.dart';
import 'backup_worker.dart';
import 'media_library.dart';

/// O backup de fotos, visto pela app: ligar e desligar, opções, correr agora e o
/// estado para o ecrã. Só existe no telemóvel (na web é `null`).
class PhotoBackup {
  PhotoBackup({
    required this.api,
    required this.store,
    required this.library,
    required this.network,
    required this.scheduler,
    this.runnerFactory,
  });

  final ApiClient api;
  final BackupStore store;
  final MediaLibrary library;
  final NetworkInfo network;
  final BackupScheduler scheduler;

  /// Para os testes: como criar o [BackupRunner] de cada passagem.
  final BackupRunner Function()? runnerFactory;

  /// Utilizador com sessão aberta (definido em [start]).
  User? _user;
  Future<BackupOutcome>? _running;

  String get _owner => '${api.baseUrl}#${_user?.id}';

  BackupRunner _newRunner() =>
      runnerFactory?.call() ??
      BackupRunner(api: api, store: store, library: library, network: network);

  Future<BackupSettings> settings() => store.readSettings();

  /// O backup está ligado PARA ESTA CONTA (se outra pessoa o ligou neste telemóvel,
  /// para esta aparece desligado).
  Future<bool> isEnabled() async {
    final s = await store.readSettings();
    return s.enabled && s.owner == _owner;
  }

  Future<BackupStatus> status() => store.readStatus();

  Future<MediaAccess> access({bool request = false}) =>
      library.access(request: request);

  Future<List<MediaAlbum>> albums() => library.albums();

  Future<void> openSettings() => library.openSettings();

  /// Depois do login (ou ao abrir a app com sessão): se o backup estiver ligado para
  /// esta conta, confirma o agendamento e faz já uma passagem.
  Future<void> start(User user) async {
    _user = user;
    if (!await isEnabled()) return;
    final s = await store.readSettings();
    await scheduler.schedule(allowMobileData: s.allowMobileData);
    unawaited(runNow());
  }

  /// A app voltou a primeiro plano.
  Future<void> resumed() async {
    if (_user != null && await isEnabled()) unawaited(runNow());
  }

  /// Ao sair da conta: pára o backup em segundo plano (sem sessão não há token, e as
  /// fotos nunca podem ir para a conta de quem entrar a seguir). As opções ficam: se
  /// a mesma pessoa voltar a entrar, [start] retoma o backup.
  Future<void> stop() async {
    _user = null;
    await scheduler.cancel();
  }

  /// Liga o backup: pede acesso às fotos e, por defeito, escolhe o álbum da câmara.
  /// Devolve `false` se o utilizador recusar o acesso.
  Future<bool> enable() async {
    if (await library.access(request: true) == MediaAccess.denied) {
      return false;
    }
    var s = await store.readSettings();
    if (s.owner != _owner) {
      s = const BackupSettings(); // outra conta: opções de origem
    }
    if (s.albumIds.isEmpty) {
      final albums = await library.albums();
      s = s.copyWith(
        albumIds: [
          for (final a in albums)
            if (a.isCamera) a.id,
        ],
      );
    }
    await store.writeSettings(
      s.copyWith(enabled: true, serverUrl: api.baseUrl, owner: _owner),
    );
    await scheduler.schedule(allowMobileData: s.allowMobileData);
    unawaited(runNow());
    return true;
  }

  Future<void> disable() async {
    final s = await store.readSettings();
    await store.writeSettings(s.copyWith(enabled: false));
    await scheduler.cancel();
  }

  /// Muda as opções (álbuns, vídeos, dados móveis).
  Future<void> update(BackupSettings next) async {
    final before = await store.readSettings();
    await store.writeSettings(next);
    if (next.enabled && next.allowMobileData != before.allowMobileData) {
      await scheduler.schedule(allowMobileData: next.allowMobileData);
    }
  }

  /// Faz uma passagem agora, na app. Se já houver uma a decorrer (aqui ou em segundo
  /// plano), não começa outra.
  Future<BackupOutcome> runNow() {
    final running = _running;
    if (running != null) return running;
    final run = _newRunner().run().whenComplete(() => _running = null);
    return _running = run;
  }
}
