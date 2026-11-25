import 'dart:convert';
import 'dart:io';

import 'backup_settings.dart';

/// Onde o backup guarda as opções, o estado e o que já foi copiado.
///
/// Há dois "donos" possíveis a correr o backup: a app aberta e o processo em segundo
/// plano do Android. Por isso:
///   - tudo fica em ficheiros (os dois veem os mesmos dados);
///   - só um de cada vez faz o backup ([tryLock]); o outro desiste.
abstract class BackupStore {
  Future<BackupSettings> readSettings();
  Future<void> writeSettings(BackupSettings settings);

  Future<BackupStatus> readStatus();
  Future<void> writeStatus(BackupStatus status);

  /// Ids das fotos já copiadas.
  Future<Set<String>> readDone();
  Future<void> addDone(String assetId);

  /// Envios a meio, por id da foto.
  Future<Map<String, PendingUpload>> readPending();
  Future<void> writePending(Map<String, PendingUpload> pending);

  /// Se o backup passou a ser de outra conta ou servidor, esquece o que foi copiado
  /// (as fotos têm de ir também para a conta nova).
  Future<void> resetIfOwnerChanged(String owner);

  /// Fica com o "trinco" do backup. Falha se outro o tiver e estiver vivo (deu sinal
  /// há menos de [stale]); um trinco mais antigo é de um processo que morreu.
  Future<bool> tryLock({Duration stale = const Duration(minutes: 2)});

  /// Sinal de vida de quem tem o trinco.
  Future<void> touchLock();
  Future<void> unlock();
}

/// [BackupStore] em ficheiros numa pasta da app.
///
/// - `settings.json`, `status.json`, `pending.json`: pequenos, escritos de forma
///   atómica (ficheiro temporário + rename), por isso nunca ficam a meio;
/// - `done.log`: um id por linha, só acrescentado. Com milhares de fotos, escrever o
///   ficheiro todo a cada foto seria lento;
/// - `lock`: criado em modo exclusivo (só um processo consegue); a data de modificação
///   é o sinal de vida.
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
      return null; // ainda não existe (ou ficou ilegível): começa do zero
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
      // Já existe: se o dono não dá sinal de vida há muito, morreu (ex.: o Android
      // fechou a app a meio). Fica-se com ele.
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
      // O trinco desapareceu (ex.: apagado à mão): não é motivo para parar.
    }
  }

  @override
  Future<void> unlock() async {
    final lock = _file('lock');
    if (await lock.exists()) await lock.delete();
  }
}
