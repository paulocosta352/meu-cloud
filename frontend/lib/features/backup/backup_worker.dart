import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:workmanager/workmanager.dart';

import '../../core/api/api_client.dart';
import '../../l10n/l10n.dart';
import '../auth/token_storage.dart';
import 'backup_runner.dart';
import 'backup_store.dart';
import 'media_library.dart';

/// Pasta onde o backup guarda as suas coisas (a mesma para a app e o segundo plano).
Future<Directory> backupDirectory() async =>
    Directory('${(await getApplicationSupportDirectory()).path}/photo_backup');

/// Agenda o backup em segundo plano. Interface para os testes.
abstract class BackupScheduler {
  /// (Re)agenda a tarefa periódica com as condições de rede escolhidas.
  Future<void> schedule({required bool allowMobileData});
  Future<void> cancel();
}

/// Agendamento com o WorkManager do Android: o próprio Android acorda a app de
/// tempos a tempos (mesmo fechada) quando as condições se verificam.
class WorkmanagerBackupScheduler implements BackupScheduler {
  static const uniqueName = 'photo-backup';
  static const taskName = 'meu-cloud.photo-backup';

  /// O Android não deixa menos de 15 minutos; 30 poupa bateria.
  static const frequency = Duration(minutes: 30);

  static bool _initialized = false;

  Future<void> _init() async {
    if (_initialized) return;
    await Workmanager().initialize(backupCallbackDispatcher);
    _initialized = true;
  }

  @override
  Future<void> schedule({required bool allowMobileData}) async {
    await _init();
    await Workmanager().registerPeriodicTask(
      uniqueName,
      taskName,
      frequency: frequency,
      constraints: Constraints(
        // unmetered = Wi-Fi ou cabo. O Android só corre a tarefa com essa rede.
        networkType: allowMobileData
            ? NetworkType.connected
            : NetworkType.unmetered,
        requiresBatteryNotLow: true,
      ),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
    );
  }

  @override
  Future<void> cancel() async {
    await _init();
    await Workmanager().cancelByUniqueName(uniqueName);
  }
}

/// Ponto de entrada do processo em segundo plano. O Android arranca um "motor" Flutter
/// sem ecrã e chama isto; não há nada da app em memória, por isso tudo é lido de novo
/// do disco (opções, token).
@pragma('vm:entry-point')
void backupCallbackDispatcher() {
  Workmanager().executeTask((task, input) async {
    WidgetsFlutterBinding.ensureInitialized();
    // Sem ecrã: as mensagens do backup vão na língua do dispositivo.
    strings = lookupAppLocalizations(
      resolveLocale(null, WidgetsBinding.instance.platformDispatcher.locales),
    );
    try {
      await runBackgroundBackup();
    } on Object catch (e) {
      debugPrint('Backup em segundo plano falhou: $e');
    }
    // true = "correu"; com false o Android repetia logo, e o backup já trata
    // sozinho de continuar na próxima vez.
    return true;
  });
}

/// Uma execução do backup em segundo plano.
Future<BackupOutcome> runBackgroundBackup() async {
  final store = FileBackupStore(await backupDirectory());
  final settings = await store.readSettings();
  if (!settings.enabled || settings.serverUrl.isEmpty) {
    return BackupOutcome.skipped;
  }
  final api = ApiClient(baseUrl: settings.serverUrl)
    ..token = await TokenStorage().read();
  return BackupRunner(
    api: api,
    store: store,
    library: PhotoManagerLibrary(),
    network: ConnectivityNetworkInfo(),
    // O Android dá ~10 min a cada tarefa: pára antes e continua na próxima.
    timeLimit: const Duration(minutes: 8),
  ).run();
}
