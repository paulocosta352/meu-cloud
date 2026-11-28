import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/files/file_entry.dart';
import 'package:meu_cloud/features/files/files_repository.dart';

import '../../helpers/analysis_json.dart';
import '../../helpers/fake_api_client.dart';

void main() {
  late FakeApiClient api;

  setUp(() => api = FakeApiClient());

  ApiException failure(int status) =>
      ApiException(code: 'X', message: 'x', statusCode: status);

  group('analysis', () {
    test('faz GET /analysis com o space e devolve o estado', () async {
      api.responder = (_) async =>
          analysisStatusJson('done', result: analysisResultJson());
      final s = await FilesRepository(api).analysis(Space.shared);
      final r = api.requests.single;
      expect(r.method, 'GET');
      expect(r.path, '/analysis');
      expect(r.query, {'space': 'shared'});
      expect(s.state, 'done');
      expect(s.result!.totalBytes, 3000);
    });

    test('numa pasta partilhada envia share', () async {
      api.responder = (_) async => analysisStatusJson('idle');
      await FilesRepository(api).forShare(7).analysis(Space.personal);
      expect(api.requests.single.query, {'space': 'personal', 'share': '7'});
    });

    test('numa pasta de disco envia external e não share', () async {
      api.responder = (_) async => analysisStatusJson('idle');
      await FilesRepository(api)
          .forShare(3, disk: true)
          .analysis(Space.personal);
      expect(api.requests.single.query, {'space': 'personal', 'external': '3'});
    });

    test('propaga ApiException', () async {
      api.responder = (_) async => throw failure(404);
      expect(
        FilesRepository(api).analysis(Space.personal),
        throwsA(isA<ApiException>()),
      );
    });
  });

  group('startAnalysis', () {
    test('faz POST /analysis com o space', () async {
      api.responder = (_) async => analysisStatusJson('scanning');
      final s = await FilesRepository(api).startAnalysis(Space.personal);
      final r = api.requests.single;
      expect(r.method, 'POST');
      expect(r.path, '/analysis');
      expect(r.query, {'space': 'personal'});
      expect(s.running, isTrue);
    });

    test('numa pasta partilhada envia share', () async {
      api.responder = (_) async => analysisStatusJson('scanning');
      await FilesRepository(api).forShare(7).startAnalysis(Space.personal);
      expect(api.requests.single.query, {'space': 'personal', 'share': '7'});
    });

    test('numa pasta de disco envia external', () async {
      api.responder = (_) async => analysisStatusJson('scanning');
      await FilesRepository(api)
          .forShare(3, disk: true)
          .startAnalysis(Space.personal);
      expect(api.requests.single.query, {'space': 'personal', 'external': '3'});
    });

    test('propaga ApiException', () async {
      api.responder = (_) async => throw failure(500);
      expect(
        FilesRepository(api).startAnalysis(Space.personal),
        throwsA(isA<ApiException>()),
      );
    });
  });

  group('analysisFolders', () {
    test('faz GET /analysis/folders com o scope e o path', () async {
      api.responder = (_) async => {'folders': <dynamic>[]};
      await FilesRepository(api).analysisFolders(Space.shared, 'A/fundo');
      final r = api.requests.single;
      expect(r.method, 'GET');
      expect(r.path, '/analysis/folders');
      expect(r.query, {'space': 'shared', 'path': 'A/fundo'});
    });

    test('converte as pastas em FolderUsage pela ordem recebida', () async {
      api.responder = (_) async => {
        'folders': [
          {'path': 'B', 'bytes': 20, 'files': 1},
          {'path': 'A', 'bytes': 18.0, 'files': 3},
        ],
      };
      final list = await FilesRepository(api)
          .analysisFolders(Space.personal, '');
      expect(list.map((f) => f.path), ['B', 'A']);
      expect(list.first.bytes, 20);
      expect(list.last.bytes, 18);
      expect(list.last.files, 3);
    });

    test('lista vazia', () async {
      api.responder = (_) async => {'folders': <dynamic>[]};
      expect(
        await FilesRepository(api).analysisFolders(Space.personal, ''),
        isEmpty,
      );
    });

    test('numa pasta partilhada envia share', () async {
      api.responder = (_) async => {'folders': <dynamic>[]};
      await FilesRepository(api)
          .forShare(7)
          .analysisFolders(Space.personal, '');
      expect(api.requests.single.query, {
        'space': 'personal',
        'share': '7',
        'path': '',
      });
    });

    test('numa pasta de disco envia external', () async {
      api.responder = (_) async => {'folders': <dynamic>[]};
      await FilesRepository(api)
          .forShare(3, disk: true)
          .analysisFolders(Space.personal, 'x');
      expect(api.requests.single.query, {
        'space': 'personal',
        'external': '3',
        'path': 'x',
      });
    });

    test('propaga ApiException', () async {
      api.responder = (_) async => throw failure(404);
      expect(
        FilesRepository(api).analysisFolders(Space.personal, ''),
        throwsA(isA<ApiException>()),
      );
    });
  });
}
