import 'dart:async';

import '../../core/api/api_client.dart';
import '../auth/auth_repository.dart';
import 'backup_runner.dart';
import 'backup_settings.dart';
import 'backup_store.dart';
import 'backup_worker.dart';
import 'media_library.dart';

/// Photo backup as seen by the app: on/off, options, run now and the
/// status for the screen. Only exists on mobile (`null` on the web).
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

  /// For tests: how to create the [BackupRunner] for each pass.
  final BackupRunner Function()? runnerFactory;

  /// Signed-in user (set in [start]).
  User? _user;
  Future<BackupOutcome>? _running;

  String get _owner => '${api.baseUrl}#${_user?.id}';

  BackupRunner _newRunner() =>
      runnerFactory?.call() ??
      BackupRunner(api: api, store: store, library: library, network: network);

  Future<BackupSettings> settings() => store.readSettings();

  /// The backup is enabled FOR THIS ACCOUNT (if someone else enabled it on this phone,
  /// it shows as disabled for this one).
  Future<bool> isEnabled() async {
    final s = await store.readSettings();
    return s.enabled && s.owner == _owner;
  }

  Future<BackupStatus> status() => store.readStatus();

  Future<MediaAccess> access({bool request = false}) =>
      library.access(request: request);

  Future<List<MediaAlbum>> albums() => library.albums();

  Future<void> openSettings() => library.openSettings();

  /// After login (or opening the app with a session): if the backup is enabled for
  /// this account, confirms the schedule and runs a pass right away.
  Future<void> start(User user) async {
    _user = user;
    if (!await isEnabled()) return;
    final s = await store.readSettings();
    await scheduler.schedule(allowMobileData: s.allowMobileData);
    unawaited(runNow());
  }

  /// The app returned to the foreground.
  Future<void> resumed() async {
    if (_user != null && await isEnabled()) unawaited(runNow());
  }

  /// On sign-out: stops the background backup (no session means no token, and the
  /// photos must never go to the account of whoever signs in next). Options are kept: if
  /// the same person signs in again, [start] resumes the backup.
  Future<void> stop() async {
    _user = null;
    await scheduler.cancel();
  }

  /// Enables the backup: asks for photo access and, by default, selects the camera album.
  /// Returns `false` if the user denies access.
  Future<bool> enable() async {
    if (await library.access(request: true) == MediaAccess.denied) {
      return false;
    }
    var s = await store.readSettings();
    if (s.owner != _owner) {
      s = const BackupSettings(); // another account: default options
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

  /// Changes the options (albums, videos, mobile data).
  Future<void> update(BackupSettings next) async {
    final before = await store.readSettings();
    await store.writeSettings(next);
    if (next.enabled && next.allowMobileData != before.allowMobileData) {
      await scheduler.schedule(allowMobileData: next.allowMobileData);
    }
  }

  /// Runs a pass now, in the app. If one is already running (here or in the
  /// background), doesn't start another.
  Future<BackupOutcome> runNow() {
    final running = _running;
    if (running != null) return running;
    final run = _newRunner().run().whenComplete(() => _running = null);
    return _running = run;
  }
}
