import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/backup/backup_runner.dart';
import 'package:meu_cloud/features/backup/backup_settings.dart';
import 'package:meu_cloud/features/backup/media_library.dart';
import 'package:meu_cloud/features/backup/photo_backup.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_backup.dart';

void main() {
  late FakeApiClient api;
  late MemoryBackupStore store;
  late FakeMediaLibrary library;
  late FakeScheduler scheduler;
  late List<int> runs;
  Completer<BackupOutcome>? finish;
  late PhotoBackup backup;

  const paulo = User(id: 1, username: 'paulo', role: 'user');
  const ana = User(id: 2, username: 'ana', role: 'user');

  setUp(() {
    api = FakeApiClient(); // baseUrl = http://fake
    store = MemoryBackupStore();
    library = FakeMediaLibrary();
    scheduler = FakeScheduler();
    runs = [];
    finish = null;
    backup = PhotoBackup(
      api: api,
      store: store,
      library: library,
      network: FakeNetwork(),
      scheduler: scheduler,
      runnerFactory: () => FakeRunner(runs, finish),
    );
  });

  group('ligar', () {
    test(
      'pede acesso, escolhe a Câmara, agenda (só Wi-Fi) e faz já uma passagem',
      () async {
        await backup.start(paulo);
        expect(await backup.enable(), isTrue);

        expect(library.requests, 1);
        expect(store.settings.enabled, isTrue);
        expect(store.settings.albumIds, ['cam']);
        expect(store.settings.serverUrl, 'http://fake');
        expect(store.settings.owner, 'http://fake#1');
        expect(scheduler.scheduled, [false]);
        expect(runs, hasLength(1));
        expect(await backup.isEnabled(), isTrue);
      },
    );

    test('acesso recusado: não liga nem agenda', () async {
      await backup.start(paulo);
      library.answer = MediaAccess.denied;
      library.currentAccess = MediaAccess.denied;
      expect(await backup.enable(), isFalse);
      expect(store.settings.enabled, isFalse);
      expect(scheduler.scheduled, isEmpty);
      expect(runs, isEmpty);
    });

    test('mantém os álbuns já escolhidos pela mesma conta', () async {
      store.settings = const BackupSettings(
        albumIds: ['wa'],
        owner: 'http://fake#1',
      );
      await backup.start(paulo);
      await backup.enable();
      expect(store.settings.albumIds, ['wa']);
    });
  });

  test('desligar cancela o segundo plano', () async {
    await backup.start(paulo);
    await backup.enable();
    await backup.disable();
    expect(store.settings.enabled, isFalse);
    expect(scheduler.cancels, 1);
    expect(await backup.isEnabled(), isFalse);
  });

  test('mudar "dados móveis" reagenda; mudar álbuns não', () async {
    await backup.start(paulo);
    await backup.enable();
    final s = await backup.settings();
    await backup.update(s.copyWith(albumIds: ['cam', 'wa']));
    expect(scheduler.scheduled, [false]);
    await backup.update(
      s.copyWith(albumIds: ['cam', 'wa'], allowMobileData: true),
    );
    expect(scheduler.scheduled, [false, true]);
    expect(store.settings.albumIds, ['cam', 'wa']);
  });

  group('sessão', () {
    test(
      'ao entrar na app com o backup ligado: reagenda e faz uma passagem',
      () async {
        store.settings = const BackupSettings(
          enabled: true,
          allowMobileData: true,
          owner: 'http://fake#1',
        );
        await backup.start(paulo);
        expect(scheduler.scheduled, [true]);
        expect(runs, hasLength(1));

        await backup.resumed(); // back in the app
        expect(runs, hasLength(2));
      },
    );

    test(
      'outra conta: para ela o backup aparece desligado e não corre',
      () async {
        store.settings = const BackupSettings(
          enabled: true,
          owner: 'http://fake#1',
        );
        await backup.start(ana);
        expect(await backup.isEnabled(), isFalse);
        expect(scheduler.scheduled, isEmpty);
        expect(runs, isEmpty);
        await backup.resumed();
        expect(runs, isEmpty);
      },
    );

    test('outra conta ao ligar: começa com as opções de origem', () async {
      store.settings = const BackupSettings(
        enabled: true,
        albumIds: ['wa'],
        allowMobileData: true,
        owner: 'http://fake#1',
      );
      await backup.start(ana);
      await backup.enable();
      expect(store.settings.owner, 'http://fake#2');
      expect(store.settings.albumIds, ['cam']);
      expect(store.settings.allowMobileData, isFalse);
    });

    test(
      'sair da conta pára o segundo plano, mas a opção fica para quando voltar',
      () async {
        await backup.start(paulo);
        await backup.enable();
        await backup.stop();
        expect(scheduler.cancels, 1);
        expect(store.settings.enabled, isTrue);
        await backup.resumed();
        expect(runs, hasLength(1)); // no session, doesn't run

        await backup.start(paulo);
        expect(runs, hasLength(2));
      },
    );
  });

  test(
    '"Fazer backup agora" com uma passagem a decorrer não começa outra',
    () async {
      finish = Completer<BackupOutcome>();
      final first = backup.runNow();
      final second = backup.runNow();
      expect(identical(first, second), isTrue);
      expect(runs, hasLength(1));
      finish!.complete(BackupOutcome.complete);
      await first;
      finish = null;
      await backup.runNow();
      expect(runs, hasLength(2));
    },
  );
}
