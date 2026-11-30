import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/gamedisk/gamedisk_repository.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/gamedisk_json.dart';

void main() {
  late FakeApiClient api;
  late GameDiskRepository repo;

  setUp(() {
    api = FakeApiClient();
    repo = GameDiskRepository(api);
  });

  group('GameDisk.fromJson', () {
    test('lê todos os campos', () {
      final d = GameDisk.fromJson(gameDiskJson(connected: true));
      expect(d.name, 'jogos');
      expect(d.target, 'iqn.2026-11.pt.meucloud:jogos');
      expect(d.backingKind, 'zvol');
      expect(d.backingPath, 'tank/jogos');
      expect(d.sizeBytes, 500 * 1024 * 1024 * 1024);
      expect(d.initiator, 'iqn.1991-05.com.microsoft:o-meu-pc');
      expect(d.connected, isTrue);
    });

    test('tamanho e PC ausentes ficam a null', () {
      final d = GameDisk.fromJson(
        gameDiskJson(sizeBytes: null, initiator: null),
      );
      expect(d.sizeBytes, isNull);
      expect(d.initiator, isNull);
    });

    test('connected ausente conta como não ligado', () {
      final j = gameDiskJson()..remove('connected');
      expect(GameDisk.fromJson(j).connected, isFalse);
    });
  });

  group('GameDiskOverview.fromJson', () {
    test('lê discos, conjuntos e endereços', () {
      final o = GameDiskOverview.fromJson(
        gameOverviewJson(pools: ['tank', 'rapido'], addresses: ['10.0.0.2']),
      );
      expect(o.supported, isTrue);
      expect(o.reason, isNull);
      expect(o.privileged, isTrue);
      expect(o.disks.single.name, 'jogos');
      expect(o.pools, ['tank', 'rapido']);
      expect(o.addresses, ['10.0.0.2']);
    });

    test('servidor não suportado traz o motivo', () {
      final o = GameDiskOverview.fromJson(
        gameOverviewJson(supported: false, reason: 'platform', disks: []),
      );
      expect(o.supported, isFalse);
      expect(o.reason, 'platform');
      expect(o.disks, isEmpty);
    });
  });

  group('overview', () {
    test('pede GET /admin/game-disks', () async {
      api.responder = (_) async => gameOverviewJson();
      final o = await repo.overview();
      expect(api.requests.single.method, 'GET');
      expect(api.requests.single.path, '/admin/game-disks');
      expect(o.disks, hasLength(1));
    });

    test('propaga o erro da API', () {
      api.responder = (_) async => throw const ApiException(
        code: 'FORBIDDEN',
        message: 'Sem permissão',
        statusCode: 403,
      );
      expect(repo.overview(), throwsA(isA<ApiException>()));
    });
  });

  group('create', () {
    Future<Map<String, dynamic>> created(RecordedRequest _) async => {
      'disk': gameDiskJson(),
      'secret': 'segredo12345',
      'addresses': ['192.168.1.10', '10.0.0.5'],
    };

    test('com conjunto ZFS envia backing zvol e devolve a password', () async {
      api.responder = created;
      final r = await repo.create(
        name: 'jogos',
        sizeGb: 500,
        initiator: 'iqn.1991-05.com.microsoft:o-meu-pc',
        pool: 'tank',
      );
      final req = api.requests.single;
      expect(req.method, 'POST');
      expect(req.path, '/admin/game-disks');
      expect(req.data, {
        'name': 'jogos',
        'sizeGb': 500,
        'initiator': 'iqn.1991-05.com.microsoft:o-meu-pc',
        'backing': {'kind': 'zvol', 'pool': 'tank'},
      });
      expect(r.secret, 'segredo12345');
      expect(r.disk.name, 'jogos');
      expect(r.addresses, ['192.168.1.10', '10.0.0.5']);
    });

    test('sem conjunto envia backing file com a pasta', () async {
      api.responder = created;
      await repo.create(
        name: 'jogos',
        sizeGb: 100,
        initiator: 'iqn.x',
        dir: '/srv/jogos',
      );
      expect((api.requests.single.data as Map)['backing'], {
        'kind': 'file',
        'dir': '/srv/jogos',
      });
    });

    test('propaga o erro da API', () {
      api.responder = (_) async => throw const ApiException(
        code: 'GAMEDISK_EXISTS',
        message: 'Já existe',
        statusCode: 409,
      );
      expect(
        repo.create(name: 'jogos', sizeGb: 10, initiator: 'iqn.x', pool: 't'),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'GAMEDISK_EXISTS'),
        ),
      );
    });
  });

  group('remove', () {
    test('envia o nome e a password para /:name/delete', () async {
      await repo.remove('jogos', password: 'minha-pass');
      final req = api.requests.single;
      expect(req.method, 'POST');
      expect(req.path, '/admin/game-disks/jogos/delete');
      expect(req.data, {'confirmName': 'jogos', 'password': 'minha-pass'});
    });

    test('propaga o erro da API', () {
      api.responder = (_) async => throw const ApiException(
        code: 'DISKS_WRONG_PASSWORD',
        message: 'Password errada',
        statusCode: 400,
      );
      expect(repo.remove('jogos', password: 'x'), throwsA(isA<ApiException>()));
    });
  });
}
