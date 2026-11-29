import 'dart:io';

import 'package:cross_file/cross_file.dart';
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

  group('download', () {
    late Directory tmp;
    late String savePath;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('meu_cloud_repo_dl_');
      savePath = '${tmp.path}${Platform.pathSeparator}a.txt';
    });

    tearDown(() => tmp.delete(recursive: true));

    test('pede /files/download com space e path e o savePath', () async {
      await repo.download(
        space: Space.shared,
        path: 'docs/a.txt',
        savePath: savePath,
      );
      final r = api.requests.single;
      expect(r.method, 'DOWNLOAD');
      expect(r.path, '/files/download');
      expect(r.query, {'space': 'shared', 'path': 'docs/a.txt'});
      expect(r.data, savePath);
    });

    test('converte o progresso em fração de 0.0 a 1.0', () async {
      final values = <double>[];
      api.downloadBytes = [];
      await repo.download(
        space: Space.personal,
        path: 'a.txt',
        savePath: savePath,
        onProgress: values.add,
      );
      values.clear();
      api.lastDownloadProgress!(25, 100);
      api.lastDownloadProgress!(100, 100);
      expect(values, [0.25, 1.0]);
    });

    test('ignora progresso com total desconhecido (<= 0)', () async {
      final values = <double>[];
      await repo.download(
        space: Space.personal,
        path: 'a.txt',
        savePath: savePath,
        onProgress: values.add,
      );
      values.clear();
      api.lastDownloadProgress!(50, -1);
      api.lastDownloadProgress!(50, 0);
      expect(values, isEmpty);
    });

    test('funciona sem onProgress', () async {
      await repo.download(
        space: Space.personal,
        path: 'a.txt',
        savePath: savePath,
      );
      api.lastDownloadProgress!(1, 2);
      expect(await File(savePath).readAsBytes(), [1, 2, 3]);
    });

    test('propaga a ApiException', () async {
      api.responder = (_) async =>
          throw const ApiException(code: 'NOT_FOUND', message: 'Não existe');
      await expectLater(
        repo.download(space: Space.personal, path: 'x', savePath: savePath),
        throwsA(isA<ApiException>()),
      );
    });
  });

  group('upload', () {
    test('envia para /files/upload com space e path na query', () async {
      await repo.upload(
        space: Space.personal,
        path: 'fotos',
        files: [XFile('/tmp/a.jpg'), XFile('/tmp/b.jpg')],
      );
      final r = api.requests.single;
      expect(r.method, 'UPLOAD');
      expect(r.path, '/files/upload');
      expect(r.query, {'space': 'personal', 'path': 'fotos'});
      expect((r.data! as List<XFile>).map((f) => f.path), [
        '/tmp/a.jpg',
        '/tmp/b.jpg',
      ]);
    });

    test('converte bytes enviados em progresso de 0.0 a 1.0', () async {
      final progress = <double>[];
      await repo.upload(
        space: Space.shared,
        path: '',
        files: [XFile('/tmp/a')],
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
        files: [XFile('/tmp/a')],
        onProgress: progress.add,
      );
      api.lastOnProgress!(10, 0);
      api.lastOnProgress!(10, -1);
      expect(progress, isEmpty);
    });

    test('sem onProgress não falha ao receber progresso', () async {
      await repo.upload(
        space: Space.shared,
        path: '',
        files: [XFile('/tmp/a')],
      );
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

  group('viewUrl com access', () {
    test('inclui o access na query quando é dado', () {
      final u = repo.viewUrl(Space.personal, 'v.mp4', access: 'tok');
      expect(u.path, '/api/v1/files/view');
      expect(u.queryParameters, {
        'space': 'personal',
        'path': 'v.mp4',
        'access': 'tok',
      });
    });

    test('sem access a query não tem o parâmetro access', () {
      final u = repo.viewUrl(Space.personal, 'v.mp4');
      expect(u.queryParameters.containsKey('access'), isFalse);
    });
  });

  group('downloadUrl', () {
    test('aponta para /files/download com space e path', () {
      final u = repo.downloadUrl(Space.shared, 'docs/a b.pdf');
      expect(u.path, '/api/v1/files/download');
      expect(u.queryParameters, {'space': 'shared', 'path': 'docs/a b.pdf'});
    });

    test('inclui o access na query quando é dado', () {
      final u = repo.downloadUrl(Space.shared, 'a.pdf', access: 'tok');
      expect(u.queryParameters['access'], 'tok');
    });

    test('não faz pedidos à API', () {
      repo.downloadUrl(Space.personal, 'a.pdf');
      expect(api.requests, isEmpty);
    });
  });

  group('fileAccess', () {
    test(
      'envia POST /files/link com space e path e devolve o access',
      () async {
        api.responder = (_) async => {'access': 'jwt-link', 'expiresIn': '15m'};
        final access = await repo.fileAccess(Space.shared, 'fotos/a.jpg');
        expect(access, 'jwt-link');
        final r = api.requests.single;
        expect(r.method, 'POST');
        expect(r.path, '/files/link');
        expect(r.query, {'space': 'shared', 'path': 'fotos/a.jpg'});
      },
    );

    test('propaga a ApiException quando o ficheiro não existe', () async {
      api.responder = (_) async => throw const ApiException(
        code: 'FILE_NOT_FOUND',
        message: 'Não existe',
      );
      await expectLater(
        repo.fileAccess(Space.personal, 'x'),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'FILE_NOT_FOUND'),
        ),
      );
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

  group('onBytes (para a velocidade)', () {
    test('upload passa os bytes enviados e o total, mesmo sem total', () async {
      final api = FakeApiClient();
      final calls = <(int, int)>[];
      await FilesRepository(api).upload(
        space: Space.personal,
        path: '',
        files: const [],
        onBytes: (d, t) => calls.add((d, t)),
      );
      api.lastOnProgress!(10, 100);
      api.lastOnProgress!(5, -1);
      expect(calls, [(10, 100), (5, -1)]);
    });

    test('download passa os bytes recebidos e o total', () async {
      final api = FakeApiClient();
      final calls = <(int, int)>[];
      final dir = Directory.systemTemp.createTempSync('meu-cloud-');
      addTearDown(() => dir.deleteSync(recursive: true));
      await FilesRepository(api).download(
        space: Space.personal,
        path: 'a.txt',
        savePath: '${dir.path}/a.txt',
        onBytes: (d, t) => calls.add((d, t)),
      );
      // O FakeApiClient chama o progresso com o tamanho do ficheiro no fim.
      expect(calls, [(3, 3)]);
    });
  });

  group('ZIP', () {
    test('zipUrl: paths repetidos e o link assinado', () {
      final api = FakeApiClient();
      final url = FilesRepository(api)
          .zipUrl(Space.shared, ['a b', 'c'], access: 'X');
      expect(url.path, '/api/v1/files/zip');
      expect(url.queryParametersAll, {
        'space': ['shared'],
        'paths': ['a b', 'c'],
        'access': ['X'],
      });
      expect(
        FilesRepository(api)
            .forShare(3)
            .zipUrl(Space.personal, ['x'])
            .queryParameters['share'],
        '3',
      );
    });

    test('zipAccess pede o link com os caminhos no corpo', () async {
      final api = FakeApiClient()..responder = (_) async => {'access': 'Z'};
      expect(await FilesRepository(api).zipAccess(Space.personal, ['a']), 'Z');
      final r = api.requests.single;
      expect(r.path, '/files/zip-link');
      expect(r.query, {'space': 'personal'});
      expect(r.data, {
        'paths': ['a'],
      });
    });

    test('nome do ZIP: o do item ou meu-cloud.zip', () {
      FileEntry e(String n) => FileEntry(
        name: n,
        path: n,
        isFolder: true,
        modifiedAt: DateTime(2026),
      );
      expect(FilesRepository.zipName([e('Férias')]), 'Férias.zip');
      expect(FilesRepository.zipName([e('a'), e('b')]), 'meu-cloud.zip');
    });
  });

  group('versões', () {
    Map<String, dynamic> versionJson(int id, int size) => {
      'id': id,
      'size': size,
      'modifiedAt': '2026-01-01T10:00:00.000Z',
      'createdAt': '2026-01-02T10:00:00.000Z',
    };

    test('versions: GET /versions com space e path', () async {
      api.responder = (_) async => {'versions': <dynamic>[]};
      await repo.versions(Space.personal, 'docs/a.txt');
      final r = api.requests.single;
      expect(r.method, 'GET');
      expect(r.path, '/versions');
      expect(r.query, {'space': 'personal', 'path': 'docs/a.txt'});
    });

    test('versions: converte a resposta e mantém a ordem', () async {
      api.responder = (_) async => {
        'versions': [versionJson(9, 100), versionJson(4, 50)],
      };
      final list = await repo.versions(Space.personal, 'a.txt');
      expect(list.map((v) => v.id), [9, 4]);
      expect(list.first.size, 100);
      expect(list.first.createdAt, DateTime.utc(2026, 1, 2, 10));
      expect(list.first.modifiedAt, DateTime.utc(2026, 1, 1, 10));
    });

    test('versions: sem versões devolve lista vazia', () async {
      api.responder = (_) async => {'versions': <dynamic>[]};
      expect(await repo.versions(Space.personal, 'a.txt'), isEmpty);
    });

    test('versions: numa pasta partilhada manda ?share=', () async {
      api.responder = (_) async => {'versions': <dynamic>[]};
      await repo.forShare(5).versions(Space.personal, 'a.txt');
      expect(api.requests.single.query, {
        'space': 'personal',
        'share': '5',
        'path': 'a.txt',
      });
    });

    test('versions: propaga ApiException', () async {
      api.responder = (_) async => throw const ApiException(
        code: 'VERSIONS_UNAVAILABLE',
        message: 'Sem versões',
        statusCode: 400,
      );
      expect(
        repo.versions(Space.personal, 'a.txt'),
        throwsA(isA<ApiException>()),
      );
    });

    test(
      'restoreVersion: POST /versions/restore com path e id no corpo',
      () async {
        await repo.restoreVersion(Space.personal, 'docs/a.txt', 9);
        final r = api.requests.single;
        expect(r.method, 'POST');
        expect(r.path, '/versions/restore');
        expect(r.query, {'space': 'personal'});
        expect(r.data, {'path': 'docs/a.txt', 'id': 9});
      },
    );

    test('restoreVersion: numa pasta partilhada manda ?share=', () async {
      await repo.forShare(5).restoreVersion(Space.personal, 'a.txt', 1);
      expect(api.requests.single.query, {'space': 'personal', 'share': '5'});
    });

    test('restoreVersion: propaga ApiException (ex.: só ver)', () async {
      api.responder = (_) async => throw const ApiException(
        code: 'FORBIDDEN',
        message: 'Sem permissão',
        statusCode: 403,
      );
      expect(
        repo.restoreVersion(Space.personal, 'a.txt', 1),
        throwsA(isA<ApiException>()),
      );
    });
  });

  group('pesquisa dentro dos ficheiros', () {
    test('scanContent: POST /content/scan com o espaço pessoal', () async {
      await repo.scanContent(Space.personal);
      final r = api.requests.single;
      expect(r.method, 'POST');
      expect(r.path, '/content/scan');
      expect(r.query, {'space': 'personal'});
    });

    test('scanContent: espaço partilhado', () async {
      await repo.scanContent(Space.shared);
      expect(api.requests.single.query, {'space': 'shared'});
    });

    test('scanContent: propaga ApiException', () async {
      api.responder = (_) async => throw const ApiException(
        code: 'X',
        message: 'falhou',
        statusCode: 500,
      );
      expect(repo.scanContent(Space.personal), throwsA(isA<ApiException>()));
    });

    test('searchContent: GET /content/search com space, q e path', () async {
      api.responder = (_) async => {'results': <dynamic>[]};
      await repo.searchContent(Space.shared, 'relatório anual', 'docs/2024');
      final r = api.requests.single;
      expect(r.method, 'GET');
      expect(r.path, '/content/search');
      expect(r.query, {
        'space': 'shared',
        'q': 'relatório anual',
        'path': 'docs/2024',
      });
    });

    test('searchContent: na raiz manda path vazio', () async {
      api.responder = (_) async => {'results': <dynamic>[]};
      await repo.searchContent(Space.personal, 'x', '');
      expect(api.requests.single.query!['path'], '');
    });

    test('searchContent: converte os resultados em ContentHit', () async {
      api.responder = (_) async => {
        'results': [
          {'path': 'docs/a.txt', 'name': 'a.txt', 'snippet': 'um «x»'},
          {'path': 'b.pdf', 'name': 'b.pdf', 'snippet': ''},
        ],
      };
      final hits = await repo.searchContent(Space.personal, 'x', '');
      expect(hits.map((h) => h.path), ['docs/a.txt', 'b.pdf']);
      expect(hits.first.snippet, 'um «x»');
      expect(hits.first.folder, 'docs');
    });

    test('searchContent: sem resultados devolve lista vazia', () async {
      api.responder = (_) async => {'results': <dynamic>[]};
      expect(await repo.searchContent(Space.personal, 'x', ''), isEmpty);
    });

    test(
      'searchContent: propaga ApiException (ex.: pesquisa longa demais)',
      () async {
        api.responder = (_) async => throw const ApiException(
          code: 'VALIDATION_ERROR',
          message: 'Pesquisa inválida',
          statusCode: 400,
        );
        expect(
          repo.searchContent(Space.personal, 'x' * 300, ''),
          throwsA(isA<ApiException>()),
        );
      },
    );
  });
}
