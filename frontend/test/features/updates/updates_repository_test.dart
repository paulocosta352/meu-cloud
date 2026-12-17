import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/updates/updates_repository.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/updates_json.dart';

void main() {
  late FakeApiClient api;
  late UpdatesRepository repo;

  setUp(() {
    api = FakeApiClient();
    repo = UpdatesRepository(api);
    api.responder = (_) async => updatesJson();
  });

  test('status faz GET /admin/updates', () async {
    await repo.status();
    expect(api.requests.single.method, 'GET');
    expect(api.requests.single.path, '/admin/updates');
  });

  test('check faz POST /admin/updates/check', () async {
    await repo.check();
    expect(api.requests.single.method, 'POST');
    expect(api.requests.single.path, '/admin/updates/check');
  });

  test('install faz POST /admin/updates/install', () async {
    await repo.install();
    expect(api.requests.single.method, 'POST');
    expect(api.requests.single.path, '/admin/updates/install');
  });

  test('setAuto faz PUT /admin/updates/settings com {auto: true}', () async {
    await repo.setAuto(true);
    expect(api.requests.single.method, 'PUT');
    expect(api.requests.single.path, '/admin/updates/settings');
    expect(api.requests.single.data, {'auto': true});
  });

  test('setAuto envia false quando se desliga', () async {
    await repo.setAuto(false);
    expect(api.requests.single.data, {'auto': false});
  });

  test('converte todos os campos do JSON', () async {
    api.responder = (_) async => updatesJson(
      current: '0.2.0',
      latest: '0.3.0',
      notes: 'Novidades',
      auto: true,
      state: 'downloading',
      error: 'UPDATE_CHECK_FAILED',
    );
    final s = await repo.status();
    expect(s.currentVersion, '0.2.0');
    expect(s.latestVersion, '0.3.0');
    expect(s.notes, 'Novidades');
    expect(s.updateAvailable, isTrue);
    expect(s.canInstall, isTrue);
    expect(s.auto, isTrue);
    expect(s.state, 'downloading');
    expect(s.error, 'UPDATE_CHECK_FAILED');
    expect(s.checkedAt, DateTime.utc(2026, 12, 1, 10));
  });

  test(
    'sem "latest" nem "checkedAt": versão nova e data ficam a null',
    () async {
      api.responder = (_) async => updatesJson(checkedAt: null);
      final s = await repo.status();
      expect(s.latestVersion, isNull);
      expect(s.notes, '');
      expect(s.checkedAt, isNull);
      expect(s.updateAvailable, isFalse);
    },
  );

  test('JSON vazio usa valores por defeito', () async {
    api.responder = (_) async => {};
    final s = await repo.status();
    expect(s.currentVersion, '?');
    expect(s.updateAvailable, isFalse);
    expect(s.canInstall, isFalse);
    expect(s.auto, isFalse);
    expect(s.state, 'idle');
  });

  test('data inválida em checkedAt fica a null', () async {
    api.responder = (_) async => updatesJson(checkedAt: 'ontem');
    expect((await repo.status()).checkedAt, isNull);
  });

  test('installing é verdadeiro só a descarregar ou a instalar', () async {
    for (final (state, expected) in [
      ('idle', false),
      ('checking', false),
      ('failed', false),
      ('downloading', true),
      ('installing', true),
    ]) {
      api.responder = (_) async => updatesJson(state: state);
      expect((await repo.status()).installing, expected, reason: state);
    }
  });

  test('propaga o ApiException do servidor', () async {
    api.responder = (_) async => throw const ApiException(
      code: 'UPDATE_CHECK_FAILED',
      message: 'Falhou',
      statusCode: 502,
    );
    await expectLater(repo.check(), throwsA(isA<ApiException>()));
  });
}
