import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/health/health_repository.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/health_json.dart';

const _error = ApiException(
  code: 'FORBIDDEN',
  message: 'Só para administradores',
  statusCode: 403,
);

void main() {
  late FakeApiClient api;

  setUp(() => api = FakeApiClient());

  group('HealthReport.fromJson', () {
    test('converte discos, pools, espaço e alertas', () {
      final r = HealthReport.fromJson(
        healthJson(
          pools: [
            {'name': 'tank', 'state': 'DEGRADED', 'capacityPercent': 85},
          ],
          active: [alertJson('Disco quente', severity: 'critical')],
          resolved: [
            alertJson('Antigo', resolvedAt: '2025-03-04T09:30:00.000Z'),
          ],
        ),
      );
      expect(r.checkedAt, DateTime.utc(2025, 3, 4, 10, 30));
      expect(r.source, 'smartctl');
      expect(r.storageAvailable, isTrue);
      expect(r.disks.single.name, 'WDC Red');
      expect(r.disks.single.kind, 'hdd');
      expect(r.disks.single.status, HealthStatus.ok);
      expect(r.disks.single.serial, 'SER1');
      expect(r.disks.single.temperatureC, 38);
      expect(r.disks.single.powerOnHours, 1200);
      expect(r.disks.single.badSectors, 0);
      expect(r.pools.single.name, 'tank');
      expect(r.pools.single.state, 'DEGRADED');
      expect(r.pools.single.capacityPercent, 85);
      expect(r.space.single.name, 'meu-cloud');
      expect(r.space.single.freeBytes, 600 * 1024 * 1024);
      expect(r.space.single.status, HealthStatus.ok);
      expect(r.active.single.critical, isTrue);
      expect(r.active.single.message, 'Disco quente');
      expect(r.active.single.resolvedAt, isNull);
      expect(r.resolved.single.critical, isFalse);
      expect(r.resolved.single.resolvedAt, DateTime.utc(2025, 3, 4, 9, 30));
    });

    test('source null e campos opcionais em falta ficam null', () {
      final r = HealthReport.fromJson(
        healthJson(
          source: null,
          disks: [
            {'name': 'X', 'status': 'ok'},
          ],
        ),
      );
      expect(r.source, isNull);
      final d = r.disks.single;
      expect(d.kind, 'unknown');
      expect(d.serial, isNull);
      expect(d.sizeBytes, isNull);
      expect(d.temperatureC, isNull);
      expect(d.powerOnHours, isNull);
      expect(d.wearPercent, isNull);
      expect(d.badSectors, isNull);
    });

    test('estados desconhecidos viram unknown', () {
      final r = HealthReport.fromJson(
        healthJson(
          disks: [
            {'name': 'A', 'status': 'estranho'},
            {'name': 'B', 'status': 'warning'},
            {'name': 'C', 'status': 'critical'},
          ],
        ),
      );
      expect(r.disks.map((d) => d.status), [
        HealthStatus.unknown,
        HealthStatus.warning,
        HealthStatus.critical,
      ]);
    });

    test('storageAvailable falso e listas vazias', () {
      final r = HealthReport.fromJson(
        healthJson(storageAvailable: false, disks: [], space: []),
      );
      expect(r.storageAvailable, isFalse);
      expect(r.disks, isEmpty);
      expect(r.space, isEmpty);
      expect(r.active, isEmpty);
    });
  });

  group('AlertCounts', () {
    test('total soma avisos e críticos', () {
      expect(const AlertCounts(2, 3).total, 5);
      expect(const AlertCounts(0, 0).total, 0);
    });
  });

  group('HealthRepository', () {
    test('report pede GET /admin/health', () async {
      api.responder = (_) async => healthJson();
      final r = await HealthRepository(api).report();
      expect(api.requests.single.method, 'GET');
      expect(api.requests.single.path, '/admin/health');
      expect(r.disks, hasLength(1));
    });

    test('checkNow pede POST /admin/health/check', () async {
      api.responder = (_) async => healthJson();
      await HealthRepository(api).checkNow();
      expect(api.requests.single.method, 'POST');
      expect(api.requests.single.path, '/admin/health/check');
    });

    test('counts pede /admin/health/alerts/count e converte', () async {
      api.responder = (_) async => {'warning': 2, 'critical': 1};
      final c = await HealthRepository(api).counts();
      expect(api.requests.single.method, 'GET');
      expect(api.requests.single.path, '/admin/health/alerts/count');
      expect(c.warning, 2);
      expect(c.critical, 1);
      expect(c.total, 3);
    });

    test('propaga o ApiException do servidor', () async {
      api.responder = (_) async => throw _error;
      final repo = HealthRepository(api);
      await expectLater(repo.report(), throwsA(isA<ApiException>()));
      await expectLater(repo.checkNow(), throwsA(isA<ApiException>()));
      await expectLater(repo.counts(), throwsA(isA<ApiException>()));
    });
  });
}
