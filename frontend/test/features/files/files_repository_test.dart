import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/files/file_entry.dart';
import 'package:meu_cloud/features/files/files_repository.dart';

import '../../helpers/fake_api_client.dart';

void main() {
  late FakeApiClient api;
  late FilesRepository repo;

  setUp(() {
    api = FakeApiClient();
    repo = FilesRepository(api);
  });

  group('list', () {
    test('envia GET /files com space e path na query', () async {
      api.responder = (_) async => {'entries': <dynamic>[]};
      await repo.list(Space.shared, 'docs/2026');
      final r = api.requests.single;
      expect(r.method, 'GET');
      expect(r.path, '/files');
      expect(r.query, {'space': 'shared', 'path': 'docs/2026'});
    });

    test('converte as entries em FileEntry', () async {
      api.responder = (_) async => {
        'entries': [
          {
            'name': 'docs',
            'path': 'docs',
            'type': 'folder',
            'modifiedAt': '2026-01-01T00:00:00Z',
          },
          {
            'name': 'a.txt',
            'path': 'a.txt',
            'type': 'file',
            'size': 10,
            'mimeType': 'text/plain',
            'modifiedAt': '2026-01-01T00:00:00Z',
          },
        ],
      };
      final list = await repo.list(Space.personal, '');
      expect(list.map((e) => e.name), ['docs', 'a.txt']);
      expect(list.first.isFolder, isTrue);
      expect(list.last.size, 10);
    });

    test('devolve lista vazia quando a pasta está vazia', () async {
      api.responder = (_) async => {'entries': <dynamic>[]};
      expect(await repo.list(Space.personal, ''), isEmpty);
    });

    test('propaga ApiException', () async {
      api.responder = (_) async =>
          throw const ApiException(code: 'NOT_FOUND', message: 'x');
      await expectLater(
        repo.list(Space.personal, 'nada'),
        throwsA(isA<ApiException>()),
      );
    });
  });

  test('delete envia DELETE /files com space e path', () async {
    await repo.delete(Space.personal, 'a.txt');
    final r = api.requests.single;
    expect(r.method, 'DELETE');
    expect(r.path, '/files');
    expect(r.query, {'space': 'personal', 'path': 'a.txt'});
  });

  test('createFolder envia space na query e path/name no corpo', () async {
    await repo.createFolder(space: Space.shared, path: 'docs', name: 'novos');
    final r = api.requests.single;
    expect(r.method, 'POST');
    expect(r.path, '/files/folders');
    expect(r.query, {'space': 'shared'});
    expect(r.data, {'path': 'docs', 'name': 'novos'});
  });

  group('upload', () {
    test('envia para /files/upload com space e path na query', () async {
      await repo.upload(
        space: Space.personal,
        path: 'fotos',
        filePaths: ['/tmp/a.jpg', '/tmp/b.jpg'],
      );
      final r = api.requests.single;
      expect(r.method, 'UPLOAD');
      expect(r.path, '/files/upload');
      expect(r.query, {'space': 'personal', 'path': 'fotos'});
      expect(r.data, ['/tmp/a.jpg', '/tmp/b.jpg']);
    });

    test('converte bytes enviados em progresso de 0.0 a 1.0', () async {
      final progress = <double>[];
      await repo.upload(
        space: Space.shared,
        path: '',
        filePaths: ['/tmp/a'],
        onProgress: progress.add,
      );
      api.lastOnProgress!(50, 200);
      api.lastOnProgress!(200, 200);
      expect(progress, [0.25, 1.0]);
    });

    test('ignora progresso quando o total é 0 ou desconhecido', () async {
      final progress = <double>[];
      await repo.upload(
        space: Space.shared,
        path: '',
        filePaths: ['/tmp/a'],
        onProgress: progress.add,
      );
      api.lastOnProgress!(10, 0);
      api.lastOnProgress!(10, -1);
      expect(progress, isEmpty);
    });

    test('sem onProgress não falha ao receber progresso', () async {
      await repo.upload(space: Space.shared, path: '', filePaths: ['/tmp/a']);
      expect(() => api.lastOnProgress!(1, 2), returnsNormally);
    });
  });

  group('viewUrl', () {
    test('aponta para /files/view com space e path na query', () {
      final u = repo.viewUrl(Space.shared, 'fotos/praia.jpg');
      expect(u.path, '/api/v1/files/view');
      expect(u.queryParameters, {'space': 'shared', 'path': 'fotos/praia.jpg'});
    });

    test('não faz pedidos à API', () {
      repo.viewUrl(Space.personal, 'a.jpg');
      expect(api.requests, isEmpty);
    });
  });

  group('authHeaders', () {
    test('devolve os cabeçalhos do ApiClient com token', () {
      api.token = 'xyz';
      expect(repo.authHeaders, {'Authorization': 'Bearer xyz'});
    });

    test('está vazio sem token', () {
      expect(repo.authHeaders, isEmpty);
    });
  });
}
