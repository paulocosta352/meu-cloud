import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/network/network_repository.dart';

import '../../helpers/fake_api_client.dart';

const _error = ApiException(
  code: 'FORBIDDEN',
  message: 'Só para administradores',
  statusCode: 403,
);

void main() {
  late FakeApiClient api;

  setUp(() => api = FakeApiClient());

  /// Fake clock: returns [start] + each of the [offsets], in order.
  DateTime Function() clockWith(List<Duration> offsets) {
    final start = DateTime.utc(2025, 1, 1);
    var i = 0;
    return () => start.add(offsets[i++]);
  }

  group('traffic', () {
    test('pede /network/traffic e converte os pontos', () async {
      api.responder = (_) async => {
        'available': true,
        'samples': [
          {
            'at': '2025-01-01T10:00:01.000Z',
            'rxPerSecond': 1500,
            'txPerSecond': 2.5,
          },
          {
            'at': '2025-01-01T10:00:02.000Z',
            'rxPerSecond': 0,
            'txPerSecond': 10,
          },
        ],
      };
      final traffic = await NetworkRepository(api).traffic();
      expect(api.requests.single.method, 'GET');
      expect(api.requests.single.path, '/network/traffic');
      expect(traffic.available, isTrue);
      expect(traffic.samples, hasLength(2));
      expect(traffic.samples.first.at, DateTime.utc(2025, 1, 1, 10, 0, 1));
      expect(traffic.samples.first.rxPerSecond, 1500.0);
      expect(traffic.samples.first.txPerSecond, 2.5);
      expect(traffic.samples.last.rxPerSecond, 0.0);
    });

    test('available false e sem pontos', () async {
      api.responder = (_) async => {'available': false, 'samples': []};
      final traffic = await NetworkRepository(api).traffic();
      expect(traffic.available, isFalse);
      expect(traffic.samples, isEmpty);
    });

    test('um available em falta conta como false', () async {
      api.responder = (_) async => {'samples': []};
      expect((await NetworkRepository(api).traffic()).available, isFalse);
    });

    test('propaga o erro da API', () async {
      api.responder = (_) async => throw _error;
      expect(NetworkRepository(api).traffic(), throwsA(isA<ApiException>()));
    });
  });

  group('testAppToServer', () {
    test('mede descarga e envio em Mbps com o relógio', () async {
      // Download: 1 s for 1,000,000 bytes = 8 Mbps. Upload: 2 s = 4 Mbps.
      api.bytesResponder = (_) async => Uint8List(1000000);
      api.responder = (_) async => {'bytes': 1000000};
      final repo = NetworkRepository(
        api,
        clock: clockWith([
          Duration.zero,
          const Duration(seconds: 1),
          const Duration(seconds: 1),
          const Duration(seconds: 3),
        ]),
      );
      final r = await repo.testAppToServer(bytes: 1000000);
      expect(r.downloadMbps, closeTo(8, 1e-9));
      expect(r.uploadMbps, closeTo(4, 1e-9));
      expect(r.latencyMs, isNull);
    });

    test(
      'pede o download com o tamanho certo e envia o mesmo tamanho',
      () async {
        api.bytesResponder = (_) async => Uint8List(500);
        await NetworkRepository(api).testAppToServer(bytes: 500);
        expect(api.bytesRequests.single.path, '/network/speedtest/download');
        expect(api.bytesRequests.single.query, {'bytes': '500'});
        final put = api.requests.single;
        expect(put.method, 'PUT');
        expect(put.path, '/network/speedtest/upload');
        expect((put.data! as Uint8List).length, 500);
      },
    );

    test('por defeito usa 10 MB', () async {
      api.bytesResponder = (_) async => Uint8List(10);
      await NetworkRepository(api).testAppToServer();
      expect(NetworkRepository.testBytes, 10000000);
      expect(api.bytesRequests.single.query, {'bytes': '10000000'});
      expect((api.requests.single.data! as Uint8List).length, 10000000);
    });

    test('a descarga conta os bytes realmente recebidos', () async {
      // Received 2,000,000 bytes in 1 s = 16 Mbps (even though less was requested).
      api.bytesResponder = (_) async => Uint8List(2000000);
      final repo = NetworkRepository(
        api,
        clock: clockWith([
          Duration.zero,
          const Duration(seconds: 1),
          const Duration(seconds: 1),
          const Duration(seconds: 2),
        ]),
      );
      final r = await repo.testAppToServer(bytes: 1000);
      expect(r.downloadMbps, closeTo(16, 1e-9));
    });

    test('tempo zero dá 0 Mbps (sem dividir por zero)', () async {
      api.bytesResponder = (_) async => Uint8List(1000);
      final fixed = DateTime.utc(2025, 1, 1);
      final r = await NetworkRepository(
        api,
        clock: () => fixed,
      ).testAppToServer(bytes: 1000);
      expect(r.downloadMbps, 0);
      expect(r.uploadMbps, 0);
    });

    test('se a descarga falhar propaga o erro e não tenta enviar', () async {
      api.bytesResponder = (_) async => throw _error;
      await expectLater(
        NetworkRepository(api).testAppToServer(bytes: 100),
        throwsA(isA<ApiException>()),
      );
      expect(api.requests, isEmpty);
    });

    test('se o envio falhar propaga o erro', () async {
      api.bytesResponder = (_) async => Uint8List(100);
      api.responder = (_) async => throw _error;
      expect(
        NetworkRepository(api).testAppToServer(bytes: 100),
        throwsA(isA<ApiException>()),
      );
    });
  });

  group('testServerInternet', () {
    test(
      'faz POST /network/internet-test e lê as velocidades e a latência',
      () async {
        api.responder = (_) async => {
          'downloadMbps': 95.5,
          'uploadMbps': 20,
          'latencyMs': 12,
          'server': 'speed.cloudflare.com',
        };
        final r = await NetworkRepository(api).testServerInternet();
        expect(api.requests.single.method, 'POST');
        expect(api.requests.single.path, '/network/internet-test');
        expect(r.downloadMbps, 95.5);
        expect(r.uploadMbps, 20.0);
        expect(r.latencyMs, 12);
      },
    );

    test('sem latência no JSON fica null', () async {
      api.responder = (_) async => {'downloadMbps': 1, 'uploadMbps': 2};
      expect(
        (await NetworkRepository(api).testServerInternet()).latencyMs,
        isNull,
      );
    });

    test('propaga o erro (ex.: INTERNET_TEST_FAILED)', () async {
      api.responder = (_) async => throw const ApiException(
        code: 'INTERNET_TEST_FAILED',
        message: 'Falhou',
        statusCode: 502,
      );
      expect(
        NetworkRepository(api).testServerInternet(),
        throwsA(isA<ApiException>()),
      );
    });
  });
}
