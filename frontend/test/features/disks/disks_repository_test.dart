import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/disks/disks_repository.dart';

import '../../helpers/disks_json.dart';
import '../../helpers/fake_api_client.dart';

void main() {
  late FakeApiClient api;
  late DisksRepository repo;

  setUp(() {
    api = FakeApiClient();
    repo = DisksRepository(api);
  });

  group('PhysicalDisk.fromJson', () {
    test('converte todos os campos', () {
      final d = PhysicalDisk.fromJson(
        diskJson(
          '/dev/sde',
          model: 'WDC',
          serial: 'S1',
          kind: 'ssd',
          hasData: true,
          blocked: 'mounted',
          partitions: [partitionJson(mount: '/mnt/x')],
        ),
      );
      expect(d.id, '/dev/sde');
      expect(d.model, 'WDC');
      expect(d.serial, 'S1');
      expect(d.sizeBytes, 2 * tib);
      expect(d.kind, 'ssd');
      expect(d.hasData, isTrue);
      expect(d.blocked, 'mounted');
      expect(d.partitions, hasLength(1));
      expect(d.partitions.first.name, '/dev/sde1');
      expect(d.partitions.first.type, 'ext4');
      expect(d.partitions.first.label, 'Fotos');
      expect(d.partitions.first.mount, '/mnt/x');
    });

    test('campos opcionais em falta ficam a null e o tipo a "unknown"', () {
      final json = diskJson('/dev/sdb')
        ..['serial'] = null
        ..remove('kind')
        ..['blocked'] = null;
      final d = PhysicalDisk.fromJson(json);
      expect(d.serial, isNull);
      expect(d.kind, 'unknown');
      expect(d.blocked, isNull);
      expect(d.hasData, isFalse);
    });

    test('aceita tamanhos em formato decimal (num)', () {
      final d = PhysicalDisk.fromJson(
        diskJson('/dev/sdb')..['sizeBytes'] = 1e9,
      );
      expect(d.sizeBytes, 1000000000);
    });
  });

  group('DisksOverview.fromJson', () {
    test('converte sistema, privilégios, discos e conjuntos', () {
      final o = DisksOverview.fromJson(
        overviewJson(
          platform: 'win32',
          privileged: false,
          missingTool: 'zfs',
          pools: [
            {
              'name': 'tank',
              'health': 'ONLINE',
              'sizeBytes': 1000,
              'mount': '/srv/tank',
            },
            {'name': 'x', 'health': '?', 'sizeBytes': null, 'mount': null},
          ],
        ),
      );
      expect(o.platform, 'win32');
      expect(o.privileged, isFalse);
      expect(o.missingTool, 'zfs');
      expect(o.disks, hasLength(4));
      expect(o.disks.first.blocked, 'system');
      expect(o.pools[0].name, 'tank');
      expect(o.pools[0].health, 'ONLINE');
      expect(o.pools[0].sizeBytes, 1000);
      expect(o.pools[0].mount, '/srv/tank');
      expect(o.pools[1].sizeBytes, isNull);
      expect(o.pools[1].mount, isNull);
    });

    test('lista vazia de discos e de conjuntos', () {
      final o = DisksOverview.fromJson(overviewJson(disks: []));
      expect(o.disks, isEmpty);
      expect(o.pools, isEmpty);
      expect(o.missingTool, isNull);
    });
  });

  group('PoolPlan.fromJson', () {
    test('converte todos os campos', () {
      final p = PoolPlan.fromJson(planJson(layout: 'parity2', tolerates: 2));
      expect(p.planId, 'abcdef0123456789abcdef0123456789');
      expect(p.name, 'meucloud');
      expect(p.layout, PoolLayout.parity2);
      expect(p.disks, hasLength(2));
      expect(p.usableBytes, 2 * tib);
      expect(p.tolerates, 2);
      expect(p.commands, hasLength(1));
      expect(p.mount, '/srv/meucloud');
    });

    test('montagem desconhecida (Windows) fica null', () {
      expect(PoolPlan.fromJson(planJson(mount: null)).mount, isNull);
    });

    test('tipo desconhecido cai em "single"', () {
      expect(
        PoolPlan.fromJson(planJson(layout: 'raid99')).layout,
        PoolLayout.single,
      );
    });

    test('lê os quatro tipos', () {
      for (final l in PoolLayout.values) {
        expect(PoolPlan.fromJson(planJson(layout: l.name)).layout, l);
      }
    });
  });

  group('PoolJob.fromJson', () {
    test('a correr', () {
      final j = PoolJob.fromJson(jobJson());
      expect(j.running, isTrue);
      expect(j.done, isFalse);
      expect(j.log, isEmpty);
      expect(j.mount, isNull);
      expect(j.error, isNull);
    });

    test('acabado com log e montagem', () {
      final j = PoolJob.fromJson(
        jobJson(
          state: 'done',
          mount: '/srv/meucloud',
          log: [logEntryJson(output: 'ok')],
        ),
      );
      expect(j.running, isFalse);
      expect(j.done, isTrue);
      expect(j.mount, '/srv/meucloud');
      expect(j.log.single.label, 'Criar o pool ZFS "meucloud"');
      expect(j.log.single.command, 'zpool create meucloud');
      expect(j.log.single.ok, isTrue);
      expect(j.log.single.output, 'ok');
    });

    test('com erro: nem a correr nem feito', () {
      final j = PoolJob.fromJson(
        jobJson(
          state: 'error',
          error: 'deu mal',
          log: [logEntryJson(ok: false, output: 'deu mal')],
        ),
      );
      expect(j.running, isFalse);
      expect(j.done, isFalse);
      expect(j.error, 'deu mal');
      expect(j.log.single.ok, isFalse);
    });

    test('passo de log sem output fica com texto vazio', () {
      final e = logEntryJson()..remove('output');
      expect(PoolJob.fromJson(jobJson(log: [e])).log.single.output, '');
    });
  });

  group('availableLayouts (igual ao servidor)', () {
    test('um disco: só "single"', () {
      for (final p in ['linux', 'win32', 'darwin']) {
        expect(availableLayouts(p, 1), [PoolLayout.single]);
      }
    });

    test('zero discos: nada', () {
      expect(availableLayouts('linux', 0), isEmpty);
    });

    test('dois discos: espelho', () {
      for (final p in ['linux', 'win32', 'darwin']) {
        expect(availableLayouts(p, 2), [PoolLayout.mirror]);
      }
    });

    test('três discos: paridade só no Linux e no Windows', () {
      expect(availableLayouts('linux', 3), [
        PoolLayout.mirror,
        PoolLayout.parity,
      ]);
      expect(availableLayouts('win32', 3), [
        PoolLayout.mirror,
        PoolLayout.parity,
      ]);
      expect(availableLayouts('darwin', 3), [PoolLayout.mirror]);
    });

    test('quatro discos: paridade dupla só no Linux', () {
      expect(availableLayouts('linux', 4), [
        PoolLayout.mirror,
        PoolLayout.parity,
        PoolLayout.parity2,
      ]);
      expect(availableLayouts('win32', 4), [
        PoolLayout.mirror,
        PoolLayout.parity,
      ]);
      expect(availableLayouts('darwin', 4), [PoolLayout.mirror]);
    });
  });

  group('pedidos', () {
    test('overview faz GET /admin/disks', () async {
      api.responder = (_) async => overviewJson();
      final o = await repo.overview();
      expect(o.disks, hasLength(4));
      expect(api.requests.single.method, 'GET');
      expect(api.requests.single.path, '/admin/disks');
    });

    test('job faz GET /admin/disks/job e devolve null sem trabalho', () async {
      api.responder = (_) async => {'job': null};
      expect(await repo.job(), isNull);
      expect(api.requests.single.method, 'GET');
      expect(api.requests.single.path, '/admin/disks/job');
    });

    test('job devolve o trabalho quando existe', () async {
      api.responder = (_) async => {'job': jobJson(state: 'done')};
      expect((await repo.job())!.done, isTrue);
    });

    test('plan envia ids, tipo, nome e wipe', () async {
      api.responder = (_) async => planJson();
      final p = await repo.plan(
        diskIds: ['/dev/sdb', '/dev/sdc'],
        layout: PoolLayout.mirror,
        name: 'tank',
        wipe: ['/dev/sdc'],
      );
      expect(p.planId, isNotEmpty);
      final r = api.requests.single;
      expect(r.method, 'POST');
      expect(r.path, '/admin/disks/plan');
      expect(r.data, {
        'diskIds': ['/dev/sdb', '/dev/sdc'],
        'layout': 'mirror',
        'name': 'tank',
        'wipe': ['/dev/sdc'],
      });
    });

    test('plan sem wipe envia uma lista vazia', () async {
      api.responder = (_) async => planJson();
      await repo.plan(
        diskIds: ['/dev/sdb'],
        layout: PoolLayout.single,
        name: 'tank',
      );
      expect((api.requests.single.data as Map)['wipe'], <String>[]);
    });

    test('create envia planId, nome e password', () async {
      api.responder = (_) async => jobJson();
      final job = await repo.create(
        planId: 'abc',
        confirmName: 'tank',
        password: 'segredo',
      );
      expect(job.running, isTrue);
      final r = api.requests.single;
      expect(r.method, 'POST');
      expect(r.path, '/admin/disks/create');
      expect(r.data, {
        'planId': 'abc',
        'confirmName': 'tank',
        'password': 'segredo',
      });
    });

    test('dismiss faz POST /admin/disks/job/dismiss', () async {
      await repo.dismiss();
      expect(api.requests.single.method, 'POST');
      expect(api.requests.single.path, '/admin/disks/job/dismiss');
    });

    test('useForStorage faz POST /admin/disks/job/use', () async {
      await repo.useForStorage();
      expect(api.requests.single.method, 'POST');
      expect(api.requests.single.path, '/admin/disks/job/use');
    });

    test('os erros do servidor passam como ApiException', () async {
      api.responder = (_) async => throw const ApiException(
        code: 'DISKS_WRONG_PASSWORD',
        message: 'Password errada',
        statusCode: 400,
      );
      await expectLater(
        repo.create(planId: 'a', confirmName: 'b', password: 'c'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            'DISKS_WRONG_PASSWORD',
          ),
        ),
      );
    });
  });

  group('troca de disco', () {
    Map<String, dynamic> detailJson({
      String state = 'DEGRADED',
      List<Map<String, dynamic>>? members,
      Map<String, dynamic>? resilver,
    }) => {
      'name': 'tank',
      'state': state,
      'members':
          members ??
          [
            {'id': 'sda', 'name': '/dev/sda', 'state': 'ONLINE', 'ok': true},
            {'id': 'sdb', 'name': '/dev/sdb', 'state': 'FAULTED', 'ok': false},
          ],
      'resilver': resilver,
    };

    test('poolDetail pede a rota do conjunto (nome codificado)', () async {
      api.responder = (_) async => detailJson();
      await repo.poolDetail('meu pool');
      expect(api.requests.single.method, 'GET');
      expect(api.requests.single.path, '/admin/disks/pools/meu%20pool');
    });

    test('poolDetail converte estado e membros', () async {
      api.responder = (_) async => detailJson();
      final d = await repo.poolDetail('tank');
      expect(d.name, 'tank');
      expect(d.state, 'DEGRADED');
      expect(d.members, hasLength(2));
      expect(d.members[0].id, 'sda');
      expect(d.members[0].name, '/dev/sda');
      expect(d.members[0].state, 'ONLINE');
      expect(d.members[0].ok, isTrue);
      expect(d.members[1].state, 'FAULTED');
      expect(d.members[1].ok, isFalse);
    });

    test('poolDetail: um membro avariado torna o conjunto degradado', () async {
      api.responder = (_) async => detailJson();
      expect((await repo.poolDetail('tank')).degraded, isTrue);
    });

    test('poolDetail: todos os membros bem não é degradado', () async {
      api.responder = (_) async => detailJson(
        state: 'ONLINE',
        members: [
          {'id': 'sda', 'name': '/dev/sda', 'state': 'ONLINE', 'ok': true},
        ],
      );
      expect((await repo.poolDetail('tank')).degraded, isFalse);
    });

    test(
      'poolDetail: sem reconstrução fica sem percentagem nem tempo',
      () async {
        api.responder = (_) async => detailJson();
        final d = await repo.poolDetail('tank');
        expect(d.resilvering, isFalse);
        expect(d.resilverPercent, isNull);
        expect(d.resilverEta, isNull);
      },
    );

    test('poolDetail: reconstrução ativa com percentagem e tempo', () async {
      api.responder = (_) async =>
          detailJson(resilver: {'active': true, 'percent': 42, 'eta': '0h12m'});
      final d = await repo.poolDetail('tank');
      expect(d.resilvering, isTrue);
      expect(d.resilverPercent, 42.0);
      expect(d.resilverEta, '0h12m');
    });

    test('poolDetail: reconstrução ativa sem percentagem nem tempo', () async {
      api.responder = (_) async =>
          detailJson(resilver: {'active': true, 'percent': null, 'eta': null});
      final d = await repo.poolDetail('tank');
      expect(d.resilvering, isTrue);
      expect(d.resilverPercent, isNull);
      expect(d.resilverEta, isNull);
    });

    test('poolDetail: reconstrução inativa não conta', () async {
      api.responder = (_) async =>
          detailJson(resilver: {'active': false, 'percent': 100, 'eta': null});
      expect((await repo.poolDetail('tank')).resilvering, isFalse);
    });

    test('poolDetail: sem membros dá lista vazia', () async {
      api.responder = (_) async => detailJson(members: []);
      final d = await repo.poolDetail('tank');
      expect(d.members, isEmpty);
      expect(d.degraded, isFalse);
    });

    test('poolDetail: erro do servidor passa como ApiException', () async {
      api.responder = (_) async => throw const ApiException(
        code: 'NOT_FOUND',
        message: 'Conjunto não existe',
        statusCode: 404,
      );
      expect(
        repo.poolDetail('x'),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'NOT_FOUND')),
      );
    });

    test(
      'planReplace envia member, newDiskId e wipe para a rota certa',
      () async {
        api.responder = (_) async => planJson();
        final p = await repo.planReplace(
          pool: 'tank',
          member: 'sdb',
          newDiskId: '/dev/sdc',
          wipe: true,
        );
        final r = api.requests.single;
        expect(r.method, 'POST');
        expect(r.path, '/admin/disks/pools/tank/replace-plan');
        expect(r.data, {
          'member': 'sdb',
          'newDiskId': '/dev/sdc',
          'wipe': true,
        });
        expect(p.planId, 'abcdef0123456789abcdef0123456789');
      },
    );

    test('planReplace: wipe é falso por omissão', () async {
      api.responder = (_) async => planJson();
      await repo.planReplace(
        pool: 'tank',
        member: 'sdb',
        newDiskId: '/dev/sdc',
      );
      expect((api.requests.single.data as Map)['wipe'], isFalse);
    });

    test('planReplace codifica o nome do conjunto na rota', () async {
      api.responder = (_) async => planJson();
      await repo.planReplace(pool: 'a/b', member: 'x', newDiskId: 'y');
      expect(api.requests.single.path, '/admin/disks/pools/a%2Fb/replace-plan');
    });

    test('planReplace: erro do servidor passa como ApiException', () async {
      api.responder = (_) async => throw const ApiException(
        code: 'DISK_TOO_SMALL',
        message: 'Disco pequeno demais',
        statusCode: 400,
      );
      expect(
        repo.planReplace(pool: 'tank', member: 'sdb', newDiskId: '/dev/sdc'),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'DISK_TOO_SMALL'),
        ),
      );
    });
  });
}
