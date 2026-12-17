import 'dart:convert';
import 'dart:io';

import 'backup_settings.dart';

/// Where the backup stores its options, status and what has been copied.
///
/// Two possible "owners" may run the backup: the open app and Android's background
/// process. Therefore:
///   - everything lives in files (both see the same data);
///   - only one at a time runs the backup ([tryLock]); the other gives up.
abstract class BackupStore {
  Future<BackupSettings> readSettings();
  Future<void> writeSettings(BackupSettings settings);

  Future<BackupStatus> readStatus();
  Future<void> writeStatus(BackupStatus status);

  /// Ids of photos already copied.
  Future<Set<String>> readDone();
  Future<void> addDone(String assetId);

  /// Uploads in progress, by photo id.
  Future<Map<String, PendingUpload>> readPending();
  Future<void> writePending(Map<String, PendingUpload> pending);

  /// If the backup now belongs to another account or server, forgets what was copied
  /// (the photos must also go to the new account).
  Future<void> resetIfOwnerChanged(String owner);

  /// Takes the backup "lock". Fails if someone else holds it and is alive (sent a heartbeat
  /// less than [stale] ago); an older lock belongs to a process that died.
  Future<bool> tryLock({Duration stale = const Duration(minutes: 2)});

  /// Heartbeat from the lock holder.
  Future<void> touchLock();
  Future<void> unlock();
}

/// File-based [BackupStore] in an app folder.
///
/// - `settings.json`, `status.json`, `pending.json`: small, written
///   atomically (temp file + rename), so they are never left half-written;
/// - `done.log`: one id per line, append-only. With thousands of photos, rewriting the
///   whole file for each photo would be slow;
/// - `lock`: created in exclusive mode (only one process succeeds); its modification time
///   is the heartbeat.
class FileBackupStore implements BackupStore {
  FileBackupStore(this.dir, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final Directory dir;
  final DateTime Function() _now;

  File _file(String name) => File('${dir.path}/$name');

  Future<Map<String, dynamic>?> _readJson(String name) async {
    try {
      return jsonDecode(await _file(name).readAsString())
          as Map<String, dynamic>;
    } on Object {
      return null; // doesn't exist yet (or became unreadable): start from scratch
    }
  }

  Future<void> _writeJson(String name, Object json) async {
    await dir.create(recursive: true);
    final tmp = _file('$name.tmp');
    await tmp.writeAsString(jsonEncode(json), flush: true);
    await tmp.rename(_file(name).path);
  }

  @override
  Future<BackupSettings> readSettings() async {
    final json = await _readJson('settings.json');
    return json == null
        ? const BackupSettings()
        : BackupSettings.fromJson(json);
  }

  @override
  Future<void> writeSettings(BackupSettings settings) =>
      _writeJson('settings.json', settings.toJson());

  @override
  Future<BackupStatus> readStatus() async {
    final json = await _readJson('status.json');
    return json == null ? const BackupStatus() : BackupStatus.fromJson(json);
  }

  @override
  Future<void> writeStatus(BackupStatus status) =>
      _writeJson('status.json', status.toJson());

  @override
  Future<Set<String>> readDone() async {
    try {
      final lines = await _file('done.log').readAsLines();
      return {
        for (final l in lines)
          if (l.isNotEmpty) l,
      };
    } on FileSystemException {
      return {};
    }
  }

  @override
  Future<void> addDone(String assetId) async {
    await dir.create(recursive: true);
    await _file('done.log')
        .writeAsString('$assetId\n', mode: FileMode.append, flush: true);
  }

  @override
  Future<Map<String, PendingUpload>> readPending() async {
    final json = await _readJson('pending.json');
    return {
      for (final e in (json ?? const {}).entries)
        e.key: PendingUpload.fromJson(e.value as Map<String, dynamic>),
    };
  }

  @override
  Future<void> writePending(Map<String, PendingUpload> pending) => _writeJson(
    'pending.json',
    {for (final e in pending.entries) e.key: e.value.toJson()},
  );

  @override
  Future<void> resetIfOwnerChanged(String owner) async {
    final file = _file('owner.txt');
    final current = await file.exists() ? await file.readAsString() : null;
    if (current == owner) return;
    for (final name in ['done.log', 'pending.json', 'status.json']) {
      final f = _file(name);
      if (await f.exists()) await f.delete();
    }
    await dir.create(recursive: true);
    await file.writeAsString(owner, flush: true);
  }

  @override
  Future<bool> tryLock({Duration stale = const Duration(minutes: 2)}) async {
    await dir.create(recursive: true);
    final lock = _file('lock');
    try {
      await lock.create(exclusive: true);
      await touchLock();
      return true;
    } on FileSystemException {
      // Already exists: if the owner hasn't sent a heartbeat for a long time, it died (e.g. Android
      // killed the app midway). Take it over.
      try {
        final age = _now().difference(await lock.lastModified());
        if (age < stale) return false;
        await lock.delete();
      } on FileSystemException {
        return false;
      }
      return tryLock(stale: stale);
    }
  }

  @override
  Future<void> touchLock() async {
    try {
      await _file('lock').setLastModified(_now());
    } on FileSystemException {
      // The lock disappeared (e.g. deleted by hand): not a reason to stop.
    }
  }

  @override
  Future<void> unlock() async {
    final lock = _file('lock');
    if (await lock.exists()) await lock.delete();
  }
}
