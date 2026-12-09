import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/setup/setup_repository.dart';

import '../../helpers/fake_api_client.dart';

const _diskJson = {
  'mount': r'D:\',
  'suggestedPath': r'D:\MeuCloud',
  'totalBytes': 1000,
  'freeBytes': 400,
  'isSystem': false,
  'isNetwork': true,
  'recommended': true,
};

void main() {
  late FakeApiClient api;
  late SetupRepository repo;

  setUp(() {
    api = FakeApiClient();
    repo = SetupRepository(api);
  });

  group('SetupDisk.fromJson', () {
    test('lê todos os campos', () {
      final d = SetupDisk.fromJson(_diskJson);
      expect(d.mount, r'D:\');
      expect(d.suggestedPath, r'D:\MeuCloud');
      expect(d.totalBytes, 1000);
      expect(d.freeBytes, 400);
      expect(d.isSystem, isFalse);
      expect(d.isNetwork, isTrue);
      expect(d.recommended, isTrue);
    });

    test('aceita tamanhos em formato decimal (num)', () {
      final d = SetupDisk.fromJson({
        ..._diskJson,
        'totalBytes': 1000.0,
        'freeBytes': 400.0,
      });
      expect(d.totalBytes, 1000);
      expect(d.freeBytes, 400);
    });
  });

  group('status', () {
    test(
      'devolve o estado quando o servidor está em modo de configuração',
      () async {
        api.responder = (_) async => {
          'setup': true,
          'needsStorage': true,
          'needsAdmin': false,
        };
        final s = await repo.status();
        expect(s!.needsStorage, isTrue);
        expect(s.needsAdmin, isFalse);
        expect(api.requests.single.method, 'GET');
        expect(api.requests.single.path, '/setup/status');
      },
    );

    test('devolve null quando setup é false', () async {
      api.responder = (_) async => {'setup': false};
      expect(await repo.status(), isNull);
    });

    test('devolve null quando a rota não existe (servidor antigo)', () async {
      api.responder = (_) async => throw const ApiException(
        code: 'ROUTE_NOT_FOUND',
        message: 'x',
        statusCode: 404,
      );
      expect(await repo.status(), isNull);
    });

    test('outros erros são propagados', () async {
      api.responder = (_) async =>
          throw const ApiException(code: 'NETWORK_ERROR', message: 'x');
      await expectLater(repo.status(), throwsA(isA<ApiException>()));
    });
  });

  group('verify', () {
    test('envia o código sem espaços à volta', () async {
      await repo.verify('  ABCD-2345 ');
      final r = api.requests.single;
      expect(r.method, 'POST');
      expect(r.path, '/setup/verify');
      expect(r.data, {'code': 'ABCD-2345'});
    });

    test('os pedidos seguintes levam o cabeçalho x-setup-code', () async {
      await repo.verify('ABCD-2345');
      api.responder = (_) async => {'disks': []};
      await repo.disks();
      expect(api.requests.last.headers, {'x-setup-code': 'ABCD-2345'});
    });

    test('com código errado não guarda o código', () async {
      api.responder = (r) async => r.path == '/setup/verify'
          ? throw const ApiException(
              code: 'SETUP_CODE_INVALID',
              message: 'x',
              statusCode: 401,
            )
          : {'disks': []};
      await expectLater(repo.verify('ZZZZ'), throwsA(isA<ApiException>()));
      await repo.disks();
      expect(api.requests.last.headers, {'x-setup-code': ''});
    });
  });

  group('disks', () {
    test('devolve a lista de discos', () async {
      api.responder = (_) async => {
        'disks': [
          _diskJson,
          {..._diskJson, 'mount': r'E:\'},
        ],
      };
      final disks = await repo.disks();
      expect(disks.map((d) => d.mount), [r'D:\', r'E:\']);
      expect(api.requests.single.path, '/setup/disks');
    });

    test('lista vazia', () async {
      api.responder = (_) async => {'disks': []};
      expect(await repo.disks(), isEmpty);
    });
  });

  group('chooseStorage', () {
    test('envia a pasta com o código e lê a resposta', () async {
      await repo.verify('K7QP-2M9X');
      api.responder = (_) async => {
        'path': '/d',
        'existing': true,
        'needsAdmin': false,
      };
      final r = await repo.chooseStorage('/mnt/dados');
      expect(r.existing, isTrue);
      expect(r.needsAdmin, isFalse);
      final req = api.requests.last;
      expect(req.path, '/setup/storage');
      expect(req.data, {'path': '/mnt/dados'});
      expect(req.headers, {'x-setup-code': 'K7QP-2M9X'});
    });

    test('campos em falta contam como false', () async {
      api.responder = (_) async => {};
      final r = await repo.chooseStorage('/x');
      expect(r.existing, isFalse);
      expect(r.needsAdmin, isFalse);
    });
  });

  group('createAdmin', () {
    test('envia utilizador, password e email', () async {
      await repo.verify('K7QP-2M9X');
      api.responder = (_) async => {'token': 't'};
      final r = await repo.createAdmin(
        username: ' ana ',
        password: ' segredo123 ',
        email: ' ana@x.pt ',
      );
      expect(r['token'], 't');
      final req = api.requests.last;
      expect(req.path, '/setup/admin');
      expect(req.data, {
        'username': 'ana',
        'password': ' segredo123 ',
        'email': 'ana@x.pt',
        'acceptTerms': true,
      });
      expect(req.headers, {'x-setup-code': 'K7QP-2M9X'});
    });

    test('não envia o email quando está vazio ou só com espaços', () async {
      await repo.createAdmin(
        username: 'ana',
        password: 'segredo123',
        email: '  ',
      );
      expect(api.requests.last.data, {
        'username': 'ana',
        'password': 'segredo123',
        'acceptTerms': true,
      });
    });

    test('não envia o email quando é null', () async {
      await repo.createAdmin(username: 'ana', password: 'segredo123');
      expect((api.requests.last.data as Map).containsKey('email'), isFalse);
    });
  });
}
