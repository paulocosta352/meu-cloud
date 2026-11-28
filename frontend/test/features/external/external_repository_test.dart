import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/external/external_repository.dart';

import '../../helpers/fake_api_client.dart';

Map<String, dynamic> folderJson({
  int id = 4,
  String name = 'Fotos',
  String path = '/mnt/d/Fotos',
  String everyone = 'none',
  bool available = true,
  List<Map<String, dynamic>> access = const [],
}) => {
  'id': id,
  'name': name,
  'path': path,
  'everyone': everyone,
  'available': available,
  'access': access,
};

void main() {
  late FakeApiClient api;
  late ExternalRepository repo;

  setUp(() {
    api = FakeApiClient();
    repo = ExternalRepository(api);
  });

  group('ExternalFolder.fromJson', () {
    test('lê todos os campos e o acesso por pessoa', () {
      final f = ExternalFolder.fromJson(
        folderJson(
          everyone: 'edit',
          available: false,
          access: [
            {'userId': 2, 'username': 'ana', 'canEdit': true},
            {'userId': 3, 'username': 'rui', 'canEdit': false},
          ],
        ),
      );
      expect(f.id, 4);
      expect(f.name, 'Fotos');
      expect(f.path, '/mnt/d/Fotos');
      expect(f.everyone, EveryoneAccess.edit);
      expect(f.available, isFalse);
      expect(f.access.map((a) => a.username), ['ana', 'rui']);
      expect(f.access.map((a) => a.canEdit), [true, false]);
      expect(f.access.first.userId, 2);
    });

    test('sem acessos fica com a lista vazia', () {
      expect(ExternalFolder.fromJson(folderJson()).access, isEmpty);
    });

    test('"available" em falta conta como indisponível', () {
      final json = folderJson()..remove('available');
      expect(ExternalFolder.fromJson(json).available, isFalse);
    });

    test('valor de "everyone" desconhecido falha', () {
      expect(
        () => ExternalFolder.fromJson(folderJson(everyone: 'tudo')),
        throwsArgumentError,
      );
    });

    test('lê cada valor de "everyone"', () {
      for (final e in EveryoneAccess.values) {
        expect(
          ExternalFolder.fromJson(folderJson(everyone: e.name)).everyone,
          e,
        );
      }
    });
  });

  group('list', () {
    test('pede GET /admin/external e converte as pastas', () async {
      api.responder = (_) async => {
        'folders': [folderJson(), folderJson(id: 5, name: 'Música')],
      };
      final folders = await repo.list();
      final r = api.requests.single;
      expect(r.method, 'GET');
      expect(r.path, '/admin/external');
      expect(folders.map((f) => f.name), ['Fotos', 'Música']);
    });

    test('lista vazia', () async {
      api.responder = (_) async => {'folders': <dynamic>[]};
      expect(await repo.list(), isEmpty);
    });

    test('propaga o erro da API', () async {
      api.responder = (_) async => throw const ApiException(
        code: 'FORBIDDEN',
        message: 'Sem permissão',
        statusCode: 403,
      );
      await expectLater(
        repo.list(),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'FORBIDDEN')),
      );
    });
  });

  group('disks e subfolders', () {
    test('disks pede /admin/external/browse sem path', () async {
      api.responder = (_) async => {
        'disks': [
          {
            'mount': '/mnt/d',
            'suggestedPath': '/mnt/d/MeuCloud',
            'totalBytes': 1000,
            'freeBytes': 400,
            'isSystem': false,
            'isNetwork': false,
            'recommended': true,
          },
        ],
      };
      final disks = await repo.disks();
      final r = api.requests.single;
      expect(r.path, '/admin/external/browse');
      expect(r.query, isNull);
      expect(disks.single.mount, '/mnt/d');
      expect(disks.single.freeBytes, 400);
    });

    test('subfolders envia o path na query e converte as pastas', () async {
      api.responder = (_) async => {
        'path': '/mnt/d',
        'folders': [
          {'name': 'Fotos', 'path': '/mnt/d/Fotos'},
          {'name': 'Vídeos', 'path': '/mnt/d/Vídeos'},
        ],
      };
      final subs = await repo.subfolders('/mnt/d');
      expect(api.requests.single.query, {'path': '/mnt/d'});
      expect(subs.map((s) => s.name), ['Fotos', 'Vídeos']);
      expect(subs.last.path, '/mnt/d/Vídeos');
    });
  });

  group('create', () {
    test('envia nome, caminho e "everyone" (por defeito none)', () async {
      api.responder = (_) async => {'folder': folderJson()};
      final f = await repo.create(name: 'Fotos', path: '/mnt/d/Fotos');
      final r = api.requests.single;
      expect(r.method, 'POST');
      expect(r.path, '/admin/external');
      expect(r.data, {
        'name': 'Fotos',
        'path': '/mnt/d/Fotos',
        'everyone': 'none',
      });
      expect(f.id, 4);
    });

    test('envia o "everyone" escolhido', () async {
      api.responder = (_) async => {'folder': folderJson(everyone: 'view')};
      final f = await repo.create(
        name: 'x',
        path: '/x',
        everyone: EveryoneAccess.view,
      );
      expect((api.requests.single.data as Map)['everyone'], 'view');
      expect(f.everyone, EveryoneAccess.view);
    });

    test('propaga o erro (ex.: pasta já juntada)', () async {
      api.responder = (_) async => throw const ApiException(
        code: 'ALREADY_EXISTS',
        message: 'Já existe',
        statusCode: 409,
      );
      await expectLater(
        repo.create(name: 'x', path: '/x'),
        throwsA(isA<ApiException>()),
      );
    });
  });

  group('update', () {
    test('usa PUT /admin/external/:id só com o que mudou (nome)', () async {
      api.responder = (_) async => {'folder': folderJson(name: 'Novo')};
      final f = await repo.update(4, name: 'Novo');
      final r = api.requests.single;
      expect(r.method, 'PUT');
      expect(r.path, '/admin/external/4');
      expect(r.data, {'name': 'Novo'});
      expect(f.name, 'Novo');
    });

    test('só o "everyone"', () async {
      api.responder = (_) async => {'folder': folderJson(everyone: 'edit')};
      await repo.update(4, everyone: EveryoneAccess.edit);
      expect(api.requests.single.data, {'everyone': 'edit'});
    });

    test('os dois ao mesmo tempo', () async {
      api.responder = (_) async => {'folder': folderJson()};
      await repo.update(4, name: 'a', everyone: EveryoneAccess.none);
      expect(api.requests.single.data, {'name': 'a', 'everyone': 'none'});
    });
  });

  group('remove', () {
    test('usa DELETE /admin/external/:id', () async {
      await repo.remove(4);
      final r = api.requests.single;
      expect(r.method, 'DELETE');
      expect(r.path, '/admin/external/4');
    });
  });

  group('setAccess', () {
    test('canEdit true dá "pode editar"', () async {
      api.responder = (_) async => {'folder': folderJson()};
      await repo.setAccess(4, 9, true);
      final r = api.requests.single;
      expect(r.method, 'PUT');
      expect(r.path, '/admin/external/4/access/9');
      expect(r.data, {'canEdit': true});
    });

    test('canEdit false dá "só ver"', () async {
      api.responder = (_) async => {'folder': folderJson()};
      await repo.setAccess(4, 9, false);
      expect(api.requests.single.data, {'canEdit': false});
    });

    test('null retira o acesso (envia canEdit: null)', () async {
      api.responder = (_) async => {'folder': folderJson()};
      await repo.setAccess(4, 9, null);
      final data = api.requests.single.data as Map;
      expect(data.containsKey('canEdit'), isTrue);
      expect(data['canEdit'], isNull);
    });

    test('devolve a pasta atualizada', () async {
      api.responder = (_) async => {
        'folder': folderJson(
          access: [
            {'userId': 9, 'username': 'ana', 'canEdit': true},
          ],
        ),
      };
      final f = await repo.setAccess(4, 9, true);
      expect(f.access.single.username, 'ana');
    });
  });

  group('users', () {
    test('pede GET /users e converte as contas', () async {
      api.responder = (_) async => {
        'users': [
          {'id': 1, 'username': 'paulo', 'role': 'admin'},
          {'id': 2, 'username': 'ana', 'role': 'user'},
        ],
      };
      final users = await repo.users();
      expect(api.requests.single.path, '/users');
      expect(users.map((u) => u.username), ['paulo', 'ana']);
      expect(users.last.id, 2);
    });
  });
}
