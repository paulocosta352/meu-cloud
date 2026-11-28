import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/files/file_entry.dart';
import 'package:meu_cloud/features/files/files_repository.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/photos_json.dart';

const _fail = ApiException(code: 'X', message: 'falhou', statusCode: 500);

void main() {
  late FakeApiClient api;
  late FilesRepository repo;

  setUp(() {
    api = FakeApiClient();
    repo = FilesRepository(api);
  });

  group('scanPhotos', () {
    test('envia POST /photos/scan com o espaço e lê o estado', () async {
      api.responder = (_) async =>
          photosStatusJson('scanning', scannedFiles: 2);
      final s = await repo.scanPhotos(Space.shared);
      final r = api.requests.single;
      expect(r.method, 'POST');
      expect(r.path, '/photos/scan');
      expect(r.query, {'space': 'shared'});
      expect(s.scanning, isTrue);
      expect(s.scannedFiles, 2);
    });

    test('propaga o erro da API', () async {
      api.responder = (_) async => throw _fail;
      await expectLater(
        repo.scanPhotos(Space.personal),
        throwsA(isA<ApiException>()),
      );
    });
  });

  group('photosStatus', () {
    test('envia GET /photos/status com o espaço', () async {
      api.responder = (_) async => photosStatusJson('done', indexed: 5);
      final s = await repo.photosStatus(Space.personal);
      final r = api.requests.single;
      expect(r.method, 'GET');
      expect(r.path, '/photos/status');
      expect(r.query, {'space': 'personal'});
      expect(s.state, 'done');
      expect(s.indexed, 5);
    });
  });

  group('photos', () {
    test('por defeito pede offset 0 e limit 200', () async {
      api.responder = (_) async => {'items': <dynamic>[], 'total': 0};
      await repo.photos(Space.personal);
      final r = api.requests.single;
      expect(r.method, 'GET');
      expect(r.path, '/photos');
      expect(r.query, {'space': 'personal', 'offset': '0', 'limit': '200'});
    });

    test('envia o offset e o limit pedidos', () async {
      api.responder = (_) async => {'items': <dynamic>[], 'total': 0};
      await repo.photos(Space.shared, offset: 200, limit: 50);
      expect(api.requests.single.query, {
        'space': 'shared',
        'offset': '200',
        'limit': '50',
      });
    });

    test('converte os itens e devolve o total', () async {
      api.responder = (_) async => {
        'items': [photoJson('a.jpg'), photoJson('v.mp4', kind: 'video')],
        'total': 7,
      };
      final page = await repo.photos(Space.personal);
      expect(page.total, 7);
      expect(page.items.map((p) => p.path), ['a.jpg', 'v.mp4']);
      expect(page.items.last.isVideo, isTrue);
    });

    test('propaga o erro da API', () async {
      api.responder = (_) async => throw _fail;
      await expectLater(
        repo.photos(Space.personal),
        throwsA(isA<ApiException>()),
      );
    });
  });

  group('photoPlaces', () {
    test('envia GET /photos/places e converte os locais', () async {
      api.responder = (_) async => {
        'places': [photoJson('a.jpg', lat: 38.7, lon: -9.1)],
      };
      final places = await repo.photoPlaces(Space.shared);
      final r = api.requests.single;
      expect(r.method, 'GET');
      expect(r.path, '/photos/places');
      expect(r.query, {'space': 'shared'});
      expect(places.single.hasLocation, isTrue);
    });

    test('sem locais devolve lista vazia', () async {
      api.responder = (_) async => {'places': <dynamic>[]};
      expect(await repo.photoPlaces(Space.personal), isEmpty);
    });
  });
}
