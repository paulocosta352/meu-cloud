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

/// Folder where the backup keeps its data (shared by the app and the background).
Future<Directory> backupDirectory() async =>
    Directory('${(await getApplicationSupportDirectory()).path}/photo_backup');

/// Schedules the background backup. Interface for tests.
abstract class BackupScheduler {
  /// (Re)schedules the periodic task with the chosen network constraints.
  Future<void> schedule({required bool allowMobileData});
  Future<void> cancel();
}

/// Scheduling with Android's WorkManager: Android itself wakes the app up
/// periodically (even when closed) when the constraints are met.
class WorkmanagerBackupScheduler implements BackupScheduler {
  static const uniqueName = 'photo-backup';
  static const taskName = 'meu-cloud.photo-backup';

  /// Android doesn't allow less than 15 minutes; 30 saves battery.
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
        // unmetered = Wi-Fi or cable. Android only runs the task on that network.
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

/// Entry point of the background process. Android starts a headless Flutter "engine"
/// and calls this; nothing from the app is in memory, so everything is re-read
/// from disk (options, token).
@pragma('vm:entry-point')
void backupCallbackDispatcher() {
  Workmanager().executeTask((task, input) async {
    WidgetsFlutterBinding.ensureInitialized();
    // No UI: backup messages use the device language.
    strings = lookupAppLocalizations(
      resolveLocale(null, WidgetsBinding.instance.platformDispatcher.locales),
    );
    try {
      await runBackgroundBackup();
    } on Object catch (e) {
      debugPrint('Backup em segundo plano falhou: $e');
    }
    // true = "ran"; with false Android would retry immediately, and the backup already
    // resumes on its own next time.
    return true;
  });
}

/// A background backup run.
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
    // Android gives each task ~10 min: stop earlier and resume next time.
    timeLimit: const Duration(minutes: 8),
  ).run();
}
