import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/server_backup/server_backup_repository.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/server_backup_json.dart';

const _error = ApiException(
  code: 'BACKUP_BUSY',
  message: 'Já está um backup a decorrer',
  statusCode: 409,
);

void main() {
  late FakeApiClient api;
  late ServerBackupRepository repo;

  setUp(() {
    api = FakeApiClient();
    repo = ServerBackupRepository(api);
  });

  group('ServerBackupTarget.fromJson', () {
    test('converte todos os campos', () {
      final t = ServerBackupTarget.fromJson(backupTargetJson());
      expect(t.id, 1);
      expect(t.name, 'Disco USB');
      expect(t.kind, ServerBackupKind.folder);
      expect(t.scheduleHour, 3);
      expect(t.keep, 30);
      expect(t.snapshots, 2);
      expect(t.lastRunAt, DateTime.utc(2025, 3, 4, 3));
      expect(t.lastSuccessAt, DateTime.utc(2025, 3, 4, 3, 5));
      expect(t.lastError, isNull);
      expect(t.lastSnapshot?.files, 120);
      expect(t.lastSnapshot?.bytes, 5 * 1024 * 1024);
    });

    test('datas e último backup a null ficam null', () {
      final t = ServerBackupTarget.fromJson(
        backupTargetJson(
          snapshots: 0,
          lastRunAt: null,
          lastSuccessAt: null,
          scheduleHour: null,
        ),
      );
      expect(t.lastRunAt, isNull);
      expect(t.lastSuccessAt, isNull);
      expect(t.lastSnapshot, isNull);
      expect(t.scheduleHour, isNull);
    });

    test('guarda o último erro', () {
      final t = ServerBackupTarget.fromJson(
        backupTargetJson(lastError: 'sem espaço'),
      );
      expect(t.lastError, 'sem espaço');
    });

    test('reconhece os três tipos e usa pasta para um tipo desconhecido', () {
      ServerBackupKind kind(String k) =>
          ServerBackupTarget.fromJson(backupTargetJson(kind: k)).kind;
      expect(kind('s3'), ServerBackupKind.s3);
      expect(kind('sftp'), ServerBackupKind.sftp);
      expect(kind('folder'), ServerBackupKind.folder);
      expect(kind('outro'), ServerBackupKind.folder);
    });
  });

  group('ServerBackupTarget.where', () {
    String where(String kind, Map<String, dynamic> settings) =>
        ServerBackupTarget.fromJson(
          backupTargetJson(kind: kind, settings: settings),
        ).where;

    test('pasta: o caminho', () {
      expect(where('folder', {'path': '/mnt/usb'}), '/mnt/usb');
    });

    test('s3 com pasta: bucket/pasta', () {
      expect(
        where('s3', {'bucket': 'cofre', 'prefix': 'meu-cloud'}),
        'cofre/meu-cloud',
      );
    });

    test('s3 sem pasta: só o bucket', () {
      expect(where('s3', {'bucket': 'cofre', 'prefix': ''}), 'cofre');
      expect(where('s3', {'bucket': 'cofre'}), 'cofre');
    });

    test('sftp: utilizador, servidor e pasta', () {
      expect(
        where('sftp', {'host': 'pi.local', 'username': 'ana', 'path': 'bk'}),
        'sftp://ana@pi.local/bk',
      );
    });

    test('sftp sem pasta não escreve "null"', () {
      expect(
        where('sftp', {'host': 'pi.local', 'username': 'ana'}),
        'sftp://ana@pi.local/',
      );
    });
  });

  group('ServerBackupJob.fromJson', () {
    test('converte os campos e calcula o progresso', () {
      final j = ServerBackupJob.fromJson(backupJobJson());
      expect(j.targetId, 1);
      expect(j.restore, isFalse);
      expect(j.phase, 'uploading');
      expect(j.filesDone, 4);
      expect(j.filesTotal, 10);
      expect(j.bytesUploaded, 512);
      expect(j.progress, 0.5);
    });

    test('kind restore marca o trabalho como restauro', () {
      expect(
        ServerBackupJob.fromJson(backupJobJson(kind: 'restore')).restore,
        isTrue,
      );
    });

    test('sem total de bytes o progresso é null', () {
      expect(
        ServerBackupJob.fromJson(backupJobJson(bytesTotal: 0, bytesDone: 0))
            .progress,
        isNull,
      );
    });
  });

  group('ServerBackupResult.fromJson', () {
    test('backup bem-sucedido', () {
      final r = ServerBackupResult.fromJson(backupResultJson());
      expect(r.ok, isTrue);
      expect(r.restore, isFalse);
      expect(r.error, isNull);
      expect(r.finishedAt, DateTime.utc(2025, 3, 4, 3, 10));
      expect(r.restored, 0);
    });

    test('erro guarda a mensagem', () {
      final r = ServerBackupResult.fromJson(
        backupResultJson(ok: false, error: 'disco cheio'),
      );
      expect(r.ok, isFalse);
      expect(r.error, 'disco cheio');
    });

    test('restauro traz os contadores', () {
      final r = ServerBackupResult.fromJson(
        backupResultJson(
          kind: 'restore',
          restore: {'restored': 3, 'unchanged': 2, 'renamed': 1, 'skipped': 0},
        ),
      );
      expect(r.restore, isTrue);
      expect(r.restored, 3);
      expect(r.unchanged, 2);
      expect(r.renamed, 1);
    });
  });

  group('ServerBackupVerify.ok', () {
    test('ok quando nada falta nem está estragado', () {
      expect(const ServerBackupVerify(10, 0, 8, 0).ok, isTrue);
    });

    test('não ok se faltam blocos', () {
      expect(const ServerBackupVerify(10, 1, 8, 0).ok, isFalse);
    });

    test('não ok se há blocos estragados', () {
      expect(const ServerBackupVerify(10, 0, 8, 2).ok, isFalse);
    });
  });

  group('pedidos', () {
    test('targets faz GET /admin/backup/targets e converte a lista', () async {
      api.responder = (_) async => {
        'targets': [backupTargetJson(), backupTargetJson(id: 2, name: 'B')],
      };
      final list = await repo.targets();
      expect(api.requests.single.method, 'GET');
      expect(api.requests.single.path, '/admin/backup/targets');
      expect(list.map((t) => t.name), ['Disco USB', 'B']);
    });

    test('status sem trabalho nem resultado', () async {
      api.responder = (_) async => {'job': null, 'last': null};
      final s = await repo.status();
      expect(api.requests.single.path, '/admin/backup/status');
      expect(s.job, isNull);
      expect(s.last, isNull);
    });

    test('status com trabalho e último resultado', () async {
      api.responder = (_) async => {
        'job': backupJobJson(),
        'last': backupResultJson(),
      };
      final s = await repo.status();
      expect(s.job?.filesDone, 4);
      expect(s.last?.ok, isTrue);
    });

    test('create envia o corpo certo e devolve existing', () async {
      api.responder = (_) async => {
        'target': backupTargetJson(),
        'existing': true,
      };
      final r = await repo.create(
        name: 'Nuvem',
        kind: ServerBackupKind.s3,
        settings: {'bucket': 'b'},
        secrets: {'accessKeyId': 'a', 'secretAccessKey': 's'},
        password: 'password-comprida',
        scheduleHour: 5,
        keep: 7,
      );
      final req = api.requests.single;
      expect(req.method, 'POST');
      expect(req.path, '/admin/backup/targets');
      expect(req.data, {
        'name': 'Nuvem',
        'kind': 's3',
        'settings': {'bucket': 'b'},
        'secrets': {'accessKeyId': 'a', 'secretAccessKey': 's'},
        'password': 'password-comprida',
        'scheduleHour': 5,
        'keep': 7,
      });
      expect(r.existing, isTrue);
      expect(r.target.name, 'Disco USB');
    });

    test('create por defeito: sem segredos, keep 30 e horário null', () async {
      api.responder = (_) async => {'target': backupTargetJson()};
      final r = await repo.create(
        name: 'x',
        kind: ServerBackupKind.folder,
        settings: {'path': '/a'},
        password: 'password-comprida',
      );
      final body = api.requests.single.data as Map;
      expect(body['secrets'], <String, String>{});
      expect(body['keep'], 30);
      expect(body['scheduleHour'], isNull);
      expect(body.containsKey('scheduleHour'), isTrue);
      expect(r.existing, isFalse);
    });

    test('update envia só os campos indicados', () async {
      api.responder = (_) async => backupTargetJson(name: 'Novo');
      final t = await repo.update(4, name: 'Novo', scheduleHour: 6, keep: 9);
      final req = api.requests.single;
      expect(req.method, 'PATCH');
      expect(req.path, '/admin/backup/targets/4');
      expect(req.data, {'name': 'Novo', 'scheduleHour': 6, 'keep': 9});
      expect(t.name, 'Novo');
    });

    test('update sem campos envia um corpo vazio', () async {
      api.responder = (_) async => backupTargetJson();
      await repo.update(4);
      expect(api.requests.single.data, <String, dynamic>{});
    });

    test('update com manualOnly envia scheduleHour null', () async {
      api.responder = (_) async => backupTargetJson(scheduleHour: null);
      await repo.update(4, manualOnly: true);
      final body = api.requests.single.data as Map;
      expect(body.containsKey('scheduleHour'), isTrue);
      expect(body['scheduleHour'], isNull);
    });

    test('manualOnly tem prioridade sobre scheduleHour', () async {
      api.responder = (_) async => backupTargetJson();
      await repo.update(4, scheduleHour: 6, manualOnly: true);
      expect((api.requests.single.data as Map)['scheduleHour'], isNull);
    });

    test('remove faz DELETE ao destino', () async {
      await repo.remove(3);
      expect(api.requests.single.method, 'DELETE');
      expect(api.requests.single.path, '/admin/backup/targets/3');
    });

    test('run faz POST /run', () async {
      await repo.run(3);
      expect(api.requests.single.method, 'POST');
      expect(api.requests.single.path, '/admin/backup/targets/3/run');
    });

    test('verify faz POST /verify e converte o resultado', () async {
      api.responder = (_) async => {
        'snapshot': 's',
        'chunks': 10,
        'missing': 1,
        'checked': 8,
        'damaged': 2,
      };
      final v = await repo.verify(3);
      expect(api.requests.single.path, '/admin/backup/targets/3/verify');
      expect(v.chunks, 10);
      expect(v.missing, 1);
      expect(v.checked, 8);
      expect(v.damaged, 2);
      expect(v.ok, isFalse);
    });

    test('snapshots faz GET e converte a lista', () async {
      api.responder = (_) async => {
        'snapshots': [snapshotJson(), snapshotJson(id: 'outro')],
      };
      final list = await repo.snapshots(3);
      expect(api.requests.single.path, '/admin/backup/targets/3/snapshots');
      expect(list.map((s) => s.id), ['2025-03-04T03-00-00-000Z', 'outro']);
    });

    test('browse envia o caminho na query', () async {
      api.responder = (_) async => {
        'items': [
          backupItemJson('users', 'cloud/users', folder: true, size: 30),
          backupItemJson('a.txt', 'cloud/a.txt', size: 5),
        ],
      };
      final items = await repo.browse(3, 'snap1', 'cloud');
      final req = api.requests.single;
      expect(req.method, 'GET');
      expect(req.path, '/admin/backup/targets/3/snapshots/snap1/browse');
      expect(req.query, {'path': 'cloud'});
      expect(items.first.folder, isTrue);
      expect(items.first.size, 30);
      expect(items.last.folder, isFalse);
      expect(items.last.path, 'cloud/a.txt');
    });

    test('restore envia o caminho no corpo', () async {
      await repo.restore(3, 'snap1', 'cloud/users/1');
      final req = api.requests.single;
      expect(req.method, 'POST');
      expect(req.path, '/admin/backup/targets/3/snapshots/snap1/restore');
      expect(req.data, {'path': 'cloud/users/1'});
    });
  });

  group('erros da API', () {
    test('passam para quem chama', () async {
      api.responder = (_) async => throw _error;
      await expectLater(repo.run(1), throwsA(_error));
      await expectLater(repo.targets(), throwsA(_error));
      await expectLater(repo.status(), throwsA(_error));
      await expectLater(repo.remove(1), throwsA(_error));
      await expectLater(repo.restore(1, 's', 'p'), throwsA(_error));
    });
  });
}
