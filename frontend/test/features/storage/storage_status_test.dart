import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/features/storage/storage_repository.dart';
import 'package:meu_cloud/features/storage/storage_status.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/storage_json.dart';

void main() {
  test(
    'fromJson de utilizador normal: sem caminho nem lista de utilizadores',
    () {
      final s = StorageStatus.fromJson(storageJson());
      expect(s.path, isNull);
      expect(s.users, isEmpty);
      expect(s.cloudFiles, 42);
      expect(s.myFiles, 30);
      expect(s.userCount, 2);
      expect(s.computedAt, DateTime.utc(2026, 11, 25, 12));
      expect(s.cloudQuota, isNull);
      expect(s.myQuota, isNull);
    },
  );

  test('fromJson de admin: caminho e uso por utilizador', () {
    final s = StorageStatus.fromJson(storageJson(admin: true));
    expect(s.path, '/mnt/cloud');
    expect(s.users.map((u) => u.username), ['paulo', 'ana']);
    expect(s.users.last.files, 2);
  });

  test('otherUsed = ocupado no disco que não é da cloud (nunca negativo)', () {
    expect(StorageStatus.fromJson(storageJson()).otherUsed, 250 * 1024 * 1024);

    final json = storageJson();
    (json['cloud'] as Map<String, dynamic>)['usedBytes'] = 999 * 1024 * 1024;
    expect(StorageStatus.fromJson(json).otherUsed, 0);
  });

  test('StorageRepository pede GET /storage', () async {
    final api = FakeApiClient()..responder = (_) async => storageJson();
    final status = await StorageRepository(api).status();
    expect(api.requests.single.method, 'GET');
    expect(api.requests.single.path, '/storage');
    expect(status.myBytes, 80 * 1024 * 1024);
  });

  test('fromJson lê as quotas', () {
    final s = StorageStatus.fromJson(
      storageJson(admin: true, cloudQuota: 1000, myQuota: 500, anaQuota: 200),
    );
    expect(s.cloudQuota, 1000);
    expect(s.myQuota, 500);
    expect(s.users.last.quotaBytes, 200);
  });

  group('StorageRepository', () {
    late FakeApiClient api;
    setUp(() => api = FakeApiClient()..responder = (_) async => storageJson());

    test('status(refresh: true) pede refresh=true', () async {
      await StorageRepository(api).status(refresh: true);
      expect(api.requests.single.query, {'refresh': 'true'});
    });

    test('status() sem refresh não envia o parâmetro', () async {
      await StorageRepository(api).status();
      expect(api.requests.single.query, isEmpty);
    });

    test('setCloudQuota faz PUT /admin/storage/quota', () async {
      await StorageRepository(api).setCloudQuota(123);
      expect(api.requests.single.method, 'PUT');
      expect(api.requests.single.path, '/admin/storage/quota');
      expect(api.requests.single.data, {'quotaBytes': 123});
    });

    test('setUserQuota com null (sem limite)', () async {
      await StorageRepository(api).setUserQuota(7, null);
      expect(api.requests.single.path, '/users/7/quota');
      expect(api.requests.single.data, {'quotaBytes': null});
    });
  });
}
