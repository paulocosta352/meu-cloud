import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/features/backup/backup_settings.dart';
import 'package:meu_cloud/features/backup/backup_store.dart';

void main() {
  late Directory tmp;
  late FileBackupStore store;
  var clock = DateTime(2026, 11, 25, 10);

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('backup_store_test');
    clock = DateTime(2026, 11, 25, 10);
    // The folder doesn't exist yet: the store creates it when needed.
    store = FileBackupStore(Directory('${tmp.path}/b'), now: () => clock);
  });
  tearDown(() => tmp.delete(recursive: true));

  test('sem ficheiros: opções e estado por defeito', () async {
    final s = await store.readSettings();
    expect(s.enabled, isFalse);
    expect(s.includeVideos, isTrue);
    expect(s.allowMobileData, isFalse);
    expect((await store.readStatus()).phase, BackupPhase.idle);
    expect(await store.readDone(), isEmpty);
    expect(await store.readPending(), isEmpty);
  });

  test('guarda e lê opções, estado e envios a meio', () async {
    await store.writeSettings(
      const BackupSettings(
        enabled: true,
        albumIds: ['cam', 'wa'],
        includeVideos: false,
        allowMobileData: true,
        serverUrl: 'http://s',
        owner: 'http://s#1',
      ),
    );
    final s = await store.readSettings();
    expect(s.albumIds, ['cam', 'wa']);
    expect(s.includeVideos, isFalse);
    expect(s.allowMobileData, isTrue);
    expect(s.owner, 'http://s#1');

    await store.writeStatus(
      BackupStatus(
        phase: BackupPhase.running,
        total: 10,
        done: 3,
        currentName: 'a.jpg',
        lastRunAt: clock,
        failures: const ['x (y)'],
      ),
    );
    final st = await store.readStatus();
    expect(st.phase, BackupPhase.running);
    expect(st.done, 3);
    expect(st.currentName, 'a.jpg');
    expect(st.lastRunAt, clock);
    expect(st.failures, ['x (y)']);

    await store.writePending({
      'f1': const PendingUpload(uploadId: 'u1', size: 9),
    });
    expect((await store.readPending())['f1']?.uploadId, 'u1');
    // Atomic write: no temporary files are left behind.
    expect(
      Directory('${tmp.path}/b').listSync().map((e) => e.path),
      everyElement(isNot(endsWith('.tmp'))),
    );
  });

  test('a lista do que foi copiado só cresce (um id por linha)', () async {
    await store.addDone('1');
    await store.addDone('2');
    expect(await store.readDone(), {'1', '2'});
    expect(await File('${tmp.path}/b/done.log').readAsString(), '1\n2\n');
  });

  test(
    'ficheiro de estado estragado: começa do zero em vez de falhar',
    () async {
      await Directory('${tmp.path}/b').create();
      await File('${tmp.path}/b/settings.json').writeAsString('{meio');
      expect((await store.readSettings()).enabled, isFalse);
    },
  );

  test('mudar de conta esquece o que foi copiado; a mesma conta não', () async {
    await store.resetIfOwnerChanged('http://s#1');
    await store.addDone('1');
    await store.writePending({
      '2': const PendingUpload(uploadId: 'u', size: 1),
    });

    await store.resetIfOwnerChanged('http://s#1');
    expect(await store.readDone(), {'1'});

    await store.resetIfOwnerChanged('http://s#2');
    expect(await store.readDone(), isEmpty);
    expect(await store.readPending(), isEmpty);
  });

  group('trinco (só um backup de cada vez)', () {
    test('o segundo não consegue; depois de largar, já consegue', () async {
      expect(await store.tryLock(), isTrue);
      expect(await store.tryLock(), isFalse);
      // Another process (another instance, same folder) can't either.
      expect(
        await FileBackupStore(store.dir, now: () => clock).tryLock(),
        isFalse,
      );
      await store.unlock();
      expect(await store.tryLock(), isTrue);
    });

    test(
      'um trinco sem sinal de vida há muito é de quem morreu: fica-se com ele',
      () async {
        expect(await store.tryLock(), isTrue);
        clock = clock.add(const Duration(minutes: 1));
        expect(await store.tryLock(), isFalse); // still "alive"
        clock = clock.add(const Duration(minutes: 5));
        expect(await store.tryLock(), isTrue);
      },
    );

    test('o sinal de vida mantém o trinco', () async {
      expect(await store.tryLock(), isTrue);
      clock = clock.add(const Duration(minutes: 5));
      await store.touchLock();
      clock = clock.add(const Duration(minutes: 1));
      expect(await store.tryLock(), isFalse);
    });
  });
}
