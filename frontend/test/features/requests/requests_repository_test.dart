import 'package:cross_file/cross_file.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/files/file_entry.dart';
import 'package:meu_cloud/features/requests/requests_repository.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/request_json.dart';

void main() {
  late FakeApiClient api;

  setUp(() => api = FakeApiClient()); // baseUrl http://fake

  group('FileRequest.fromJson', () {
    test('lê todos os campos', () {
      final r = FileRequest.fromJson(requestJson(hasPassword: true));
      expect(r.id, 1);
      expect(r.token, '1.abc');
      expect(r.space, Space.personal);
      expect(r.path, 'Casamento');
      expect(r.title, 'Fotos');
      expect(r.hasPassword, isTrue);
      expect(r.expiresAt, DateTime.utc(2026, 12, 3, 10));
    });

    test('espaço "shared" passa a Space.shared', () {
      expect(
        FileRequest.fromJson(requestJson(space: 'shared')).space,
        Space.shared,
      );
    });

    test('sem validade: expiresAt é null e nunca expira', () {
      final r = FileRequest.fromJson(requestJson(expiresAt: null));
      expect(r.expiresAt, isNull);
      expect(r.isExpired(DateTime(2100)), isFalse);
    });

    test('hasPassword em falta conta como false', () {
      final json = requestJson()..remove('hasPassword');
      expect(FileRequest.fromJson(json).hasPassword, isFalse);
    });

    test('a pasta raiz tem caminho vazio', () {
      expect(FileRequest.fromJson(requestJson(path: '')).path, '');
    });

    test('isExpired: antes da data não, na data e depois sim', () {
      final r = FileRequest.fromJson(requestJson());
      expect(r.isExpired(DateTime.utc(2026, 12, 3, 9, 59)), isFalse);
      expect(r.isExpired(DateTime.utc(2026, 12, 3, 10)), isTrue);
      expect(r.isExpired(DateTime.utc(2026, 12, 4)), isTrue);
    });
  });

  group('FileRequestsRepository', () {
    late FileRequestsRepository repo;
    setUp(() => repo = FileRequestsRepository(api));

    test('urlOf devolve <servidor>/r/<token>', () {
      final r = FileRequest.fromJson(requestJson(id: 5));
      expect(repo.urlOf(r), 'http://fake/r/5.abc');
    });

    test('create envia espaço, pasta, título, validade e password', () async {
      api.responder = (_) async => {'request': requestJson(hasPassword: true)};
      final r = await repo.create(
        space: Space.shared,
        path: 'Equipa',
        title: 'Relatórios',
        expiresInDays: 30,
        password: 'gato',
      );
      final sent = api.requests.single;
      expect(sent.method, 'POST');
      expect(sent.path, '/file-requests');
      expect(sent.query, {'space': 'shared'});
      expect(sent.data, {
        'path': 'Equipa',
        'title': 'Relatórios',
        'expiresInDays': 30,
        'password': 'gato',
      });
      expect(r.hasPassword, isTrue);
    });

    test('create sem password, vazia ou só com espaços não a envia', () async {
      api.responder = (_) async => {'request': requestJson()};
      for (final password in [null, '', '   ']) {
        await repo.create(
          space: Space.personal,
          path: 'a',
          title: 't',
          expiresInDays: 7,
          password: password,
        );
      }
      expect(api.requests, hasLength(3));
      for (final r in api.requests) {
        expect((r.data! as Map).containsKey('password'), isFalse);
      }
    });

    test('create sem validade envia expiresInDays null', () async {
      api.responder = (_) async => {'request': requestJson(expiresAt: null)};
      final r = await repo.create(
        space: Space.personal,
        path: 'a',
        title: 't',
        expiresInDays: null,
      );
      expect((api.requests.single.data! as Map)['expiresInDays'], isNull);
      expect(r.expiresAt, isNull);
    });

    test('create propaga o erro do servidor', () async {
      api.responder = (_) async => throw const ApiException(
        code: 'FILE_NOT_FOUND',
        message: 'Ficheiro ou pasta não encontrado',
        statusCode: 404,
      );
      expect(
        repo.create(
          space: Space.personal,
          path: 'x',
          title: 't',
          expiresInDays: 7,
        ),
        throwsA(isA<ApiException>()),
      );
    });

    test('mine pede GET /file-requests e converte a lista', () async {
      api.responder = (_) async => {
        'requests': [requestJson(), requestJson(id: 2, title: 'Outro')],
      };
      final list = await repo.mine();
      expect(api.requests.single.method, 'GET');
      expect(api.requests.single.path, '/file-requests');
      expect(list.map((r) => r.title), ['Fotos', 'Outro']);
    });

    test('mine sem pedidos devolve lista vazia', () async {
      api.responder = (_) async => {'requests': <Object>[]};
      expect(await repo.mine(), isEmpty);
    });

    test('revoke apaga /file-requests/<id>', () async {
      await repo.revoke(4);
      expect(api.requests.single.method, 'DELETE');
      expect(api.requests.single.path, '/file-requests/4');
    });

    test('revoke propaga o erro do servidor', () async {
      api.responder = (_) async => throw const ApiException(
        code: 'REQUEST_NOT_FOUND',
        message: 'x',
        statusCode: 404,
      );
      expect(repo.revoke(4), throwsA(isA<ApiException>()));
    });
  });

  group('PublicRequestInfo.fromJson', () {
    test('lê título, dono e needsPassword', () {
      final i = PublicRequestInfo.fromJson({
        'title': 'Fotos',
        'owner': 'ana',
        'needsPassword': true,
      });
      expect(i.title, 'Fotos');
      expect(i.owner, 'ana');
      expect(i.needsPassword, isTrue);
    });

    test('campos em falta ficam vazios e sem password', () {
      final i = PublicRequestInfo.fromJson({});
      expect(i.title, '');
      expect(i.owner, '');
      expect(i.needsPassword, isFalse);
    });

    test('só com needsPassword (pedido protegido, sem desbloquear)', () {
      final i = PublicRequestInfo.fromJson({'needsPassword': true});
      expect(i.needsPassword, isTrue);
    });
  });

  group('PublicRequestClient', () {
    late PublicRequestClient client;
    setUp(() => client = PublicRequestClient(api, '1.abc'));

    test('info sem acesso não leva query', () async {
      api.responder = (_) async => {
        'title': 'Fotos',
        'owner': 'ana',
        'needsPassword': false,
      };
      final info = await client.info();
      expect(api.requests.single.method, 'GET');
      expect(api.requests.single.path, '/public/requests/1.abc');
      expect(api.requests.single.query, isEmpty);
      expect(info.title, 'Fotos');
    });

    test('unlock envia a password e guarda o acesso', () async {
      api.responder = (_) async => {'access': 'ACESSO'};
      await client.unlock('gato');
      final sent = api.requests.single;
      expect(sent.method, 'POST');
      expect(sent.path, '/public/requests/1.abc/unlock');
      expect(sent.data, {'password': 'gato'});
      expect(client.access, 'ACESSO');
    });

    test(
      'unlock com password errada propaga o erro, sem guardar acesso',
      () async {
        api.responder = (_) async => throw const ApiException(
          code: 'LINK_PASSWORD_WRONG',
          message: 'Password errada',
          statusCode: 401,
        );
        await expectLater(client.unlock('x'), throwsA(isA<ApiException>()));
        expect(client.access, isNull);
      },
    );

    test('depois de desbloquear, info leva o acesso na query', () async {
      api.responder = (r) async =>
          r.path.endsWith('/unlock') ? {'access': 'ACESSO'} : {};
      await client.unlock('gato');
      await client.info();
      expect(api.requests.last.query, {'access': 'ACESSO'});
    });

    test('upload sem acesso nem nome: rota certa e query vazia', () async {
      api.responder = (_) async => {
        'received': ['a.jpg', 'b (1).jpg'],
      };
      final files = [XFile('a.jpg'), XFile('b.jpg')];
      final received = await client.upload(files);
      final sent = api.requests.single;
      expect(sent.method, 'UPLOAD');
      expect(sent.path, '/public/requests/1.abc/upload');
      expect(sent.query, isEmpty);
      expect(sent.data, files);
      expect(received, ['a.jpg', 'b (1).jpg']);
    });

    test(
      'upload leva access e from na query (from sem espaços nas pontas)',
      () async {
        api.responder = (r) async => r.path.endsWith('/unlock')
            ? {'access': 'ACESSO'}
            : {'received': <String>[]};
        await client.unlock('gato');
        await client.upload([XFile('a.jpg')], from: '  Tia Maria ');
        expect(api.requests.last.query, {
          'access': 'ACESSO',
          'from': 'Tia Maria',
        });
      },
    );

    test('upload com from vazio ou só com espaços não envia from', () async {
      api.responder = (_) async => {'received': <String>[]};
      await client.upload([XFile('a.jpg')], from: '');
      await client.upload([XFile('a.jpg')], from: '   ');
      expect(api.requests[0].query, isEmpty);
      expect(api.requests[1].query, isEmpty);
    });

    test('upload repassa o progresso', () async {
      api.responder = (_) async => {'received': <String>[]};
      final progress = <(int, int)>[];
      await client.upload([
        XFile('a.jpg'),
      ], onProgress: (s, t) => progress.add((s, t)));
      api.lastOnProgress!(5, 10);
      expect(progress, [(5, 10)]);
    });

    test('upload propaga o erro do servidor', () async {
      api.responder = (_) async => throw const ApiException(
        code: 'QUOTA_EXCEEDED',
        message: 'Sem espaço',
        statusCode: 413,
      );
      expect(
        client.upload([XFile('a.jpg')]),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'QUOTA_EXCEEDED'),
        ),
      );
    });
  });
}
