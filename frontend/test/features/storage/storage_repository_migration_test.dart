import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/storage/storage_repository.dart';

import '../../helpers/fake_api_client.dart';

const _diskJson = {
  'mount': '/mnt/dados',
  'suggestedPath': '/mnt/dados/MeuCloud',
  'totalBytes': 1000,
  'freeBytes': 400,
  'isSystem': false,
  'isNetwork': false,
  'recommended': true,
};

void main() {
  late FakeApiClient api;
  late StorageRepository repo;

  setUp(() {
    api = FakeApiClient();
    repo = StorageRepository(api);
  });

  group('MigrationStatus.fromJson', () {
    test('lê todos os campos', () {
      final s = MigrationStatus.fromJson({
        'state': 'copying',
        'from': '/a',
        'to': '/b',
        'totalBytes': 200,
        'copiedBytes': 50,
        'totalFiles': 4,
        'copiedFiles': 1,
        'current': 'users/1/x.txt',
        'error': null,
        'previous': {'path': '/velho', 'migratedAt': '2026-01-01T00:00:00Z'},
      });
      expect(s.state, 'copying');
      expect(s.from, '/a');
      expect(s.to, '/b');
      expect(s.totalBytes, 200);
      expect(s.copiedBytes, 50);
      expect(s.totalFiles, 4);
      expect(s.copiedFiles, 1);
      expect(s.current, 'users/1/x.txt');
      expect(s.previous, '/velho');
    });

    test('sem campos fica idle com zeros e sem previous', () {
      final s = MigrationStatus.fromJson({});
      expect(s.state, 'idle');
      expect(s.totalBytes, 0);
      expect(s.copiedFiles, 0);
      expect(s.previous, isNull);
      expect(s.error, isNull);
    });

    test('previous null fica null', () {
      expect(MigrationStatus.fromJson({'previous': null}).previous, isNull);
    });

    test('running só em copying e verifying', () {
      bool running(String state) =>
          MigrationStatus.fromJson({'state': state}).running;
      expect(running('copying'), isTrue);
      expect(running('verifying'), isTrue);
      expect(running('idle'), isFalse);
      expect(running('done'), isFalse);
      expect(running('failed'), isFalse);
    });

    test('fraction é copiado/total', () {
      final s = MigrationStatus.fromJson({
        'totalBytes': 200,
        'copiedBytes': 50,
      });
      expect(s.fraction, 0.25);
    });

    test('fraction é null quando o total é zero', () {
      expect(MigrationStatus.fromJson({'totalBytes': 0}).fraction, isNull);
    });

    test('aceita números decimais (num)', () {
      final s = MigrationStatus.fromJson({
        'totalBytes': 10.0,
        'copiedBytes': 5.0,
      });
      expect(s.totalBytes, 10);
      expect(s.copiedBytes, 5);
    });
  });

  group('StorageRepository (mudar de disco)', () {
    test('disks pede /admin/storage/disks e lê a resposta', () async {
      api.responder = (_) async => {
        'current': '/mnt/cloud',
        'fixedByEnv': true,
        'disks': [_diskJson],
      };
      final d = await repo.disks();
      expect(api.requests.single.method, 'GET');
      expect(api.requests.single.path, '/admin/storage/disks');
      expect(d.current, '/mnt/cloud');
      expect(d.fixedByEnv, isTrue);
      expect(d.disks.single.mount, '/mnt/dados');
      expect(d.disks.single.recommended, isTrue);
    });

    test('disks sem fixedByEnv assume false', () async {
      api.responder = (_) async => {'current': '/x', 'disks': <Object>[]};
      final d = await repo.disks();
      expect(d.fixedByEnv, isFalse);
      expect(d.disks, isEmpty);
    });

    test('migration pede GET /admin/storage/migration', () async {
      api.responder = (_) async => {'state': 'verifying'};
      final s = await repo.migration();
      expect(api.requests.single.method, 'GET');
      expect(api.requests.single.path, '/admin/storage/migration');
      expect(s.state, 'verifying');
    });

    test('startMigration envia o caminho no corpo', () async {
      api.responder = (_) async => {'state': 'copying', 'to': '/novo'};
      final s = await repo.startMigration('/novo');
      final r = api.requests.single;
      expect(r.method, 'POST');
      expect(r.path, '/admin/storage/migration');
      expect(r.data, {'path': '/novo'});
      expect(s.running, isTrue);
    });

    test('startMigration propaga o erro da API', () async {
      api.responder = (_) async => throw const ApiException(
        code: 'STORAGE_PATH_INVALID',
        message: 'Pasta inválida',
        statusCode: 400,
      );
      expect(
        () => repo.startMigration('x'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            'STORAGE_PATH_INVALID',
          ),
        ),
      );
    });

    test('cancelMigration faz DELETE /admin/storage/migration', () async {
      await repo.cancelMigration();
      expect(api.requests.single.method, 'DELETE');
      expect(api.requests.single.path, '/admin/storage/migration');
    });

    test(
      'dismissMigration faz POST /admin/storage/migration/dismiss',
      () async {
        await repo.dismissMigration();
        expect(api.requests.single.method, 'POST');
        expect(api.requests.single.path, '/admin/storage/migration/dismiss');
      },
    );
  });
}
