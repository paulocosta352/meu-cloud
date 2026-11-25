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
}
