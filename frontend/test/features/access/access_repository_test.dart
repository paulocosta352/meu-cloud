import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/access/access_repository.dart';

import '../../helpers/access_json.dart';
import '../../helpers/fake_api_client.dart';

void main() {
  late FakeApiClient api;
  late AccessRepository repo;

  setUp(() {
    api = FakeApiClient()..responder = (_) async => accessJson();
    repo = AccessRepository(api);
  });

  group('AccessStatus.fromJson', () {
    test('converte todos os campos de um estado completo', () {
      final s = AccessStatus.fromJson(
        accessJson(
          tailscaleEnabled: true,
          domain: 'cloud.exemplo.pt',
          email: 'a@exemplo.pt',
          domainPublicOnly: false,
          httpsPort: 8443,
          listening: true,
          httpsError: 'x',
          tailscaleState: 'ok',
          tailscaleValidTo: '2026-03-04T10:00:00.000Z',
          domainState: 'error',
          domainError: 'falhou',
          domainValidTo: '2026-04-05T10:00:00.000Z',
          port80Listening: true,
          port80Error: 'ocupada',
          resolvesTo: ['1.2.3.4', '5.6.7.8'],
          publicUrl: 'https://cloud.exemplo.pt:8443',
        ),
      );
      expect(s.httpsListening, isTrue);
      expect(s.httpsPort, 8443);
      expect(s.httpsError, 'x');
      expect(s.tailscaleEnabled, isTrue);
      expect(s.tailscaleInstalled, isTrue);
      expect(s.tailscaleRunning, isTrue);
      expect(s.tailscaleHttpsEnabled, isTrue);
      expect(s.tailscaleHost, 'srv.tail1234.ts.net');
      expect(s.tailscaleJob, CertJob.ok);
      expect(s.tailscaleValidTo, DateTime.utc(2026, 3, 4, 10));
      expect(s.domain, 'cloud.exemplo.pt');
      expect(s.email, 'a@exemplo.pt');
      expect(s.domainPublicOnly, isFalse);
      expect(s.domainJob, CertJob.error);
      expect(s.domainError, 'falhou');
      expect(s.domainValidTo, DateTime.utc(2026, 4, 5, 10));
      expect(s.port80Listening, isTrue);
      expect(s.port80Error, 'ocupada');
      expect(s.resolvesTo, ['1.2.3.4', '5.6.7.8']);
      expect(s.publicUrl, 'https://cloud.exemplo.pt:8443');
    });

    test('campos a null ficam null e os booleanos assumem o valor seguro', () {
      final s = AccessStatus.fromJson(
        accessJson(
          installed: false,
          backendState: null,
          hostname: null,
          httpsEnabled: false,
        ),
      );
      expect(s.tailscaleInstalled, isFalse);
      expect(s.tailscaleRunning, isFalse);
      expect(s.tailscaleHttpsEnabled, isFalse);
      expect(s.tailscaleHost, isNull);
      expect(s.tailscaleValidTo, isNull);
      expect(s.domain, isNull);
      expect(s.email, isNull);
      expect(s.domainValidTo, isNull);
      expect(s.httpsError, isNull);
      expect(s.port80Error, isNull);
      expect(s.resolvesTo, isEmpty);
      expect(s.publicUrl, isNull);
      expect(s.httpsListening, isFalse);
      expect(s.port80Listening, isFalse);
    });

    test('a Tailscale só conta como ligada com o estado Running', () {
      bool running(String state) =>
          AccessStatus.fromJson(accessJson(backendState: state))
              .tailscaleRunning;
      expect(running('Running'), isTrue);
      expect(running('Stopped'), isFalse);
      expect(running('NeedsLogin'), isFalse);
    });

    test('"só públicos" assume ligado quando não vem no JSON', () {
      final json = accessJson();
      (json['settings'] as Map).remove('domainPublicOnly');
      expect(AccessStatus.fromJson(json).domainPublicOnly, isTrue);
    });

    test('a porta aceita números decimais do JSON', () {
      final json = accessJson();
      (json['https'] as Map)['port'] = 8443.0;
      expect(AccessStatus.fromJson(json).httpsPort, 8443);
    });

    test('estados desconhecidos ou em falta ficam em repouso', () {
      CertJob job(String state) =>
          AccessStatus.fromJson(accessJson(tailscaleState: state)).tailscaleJob;
      expect(job('idle'), CertJob.idle);
      expect(job('working'), CertJob.working);
      expect(job('ok'), CertJob.ok);
      expect(job('error'), CertJob.error);
      expect(job('qualquer coisa'), CertJob.idle);
      final json = accessJson();
      (json['tailscale'] as Map).remove('state');
      expect(AccessStatus.fromJson(json).tailscaleJob, CertJob.idle);
    });
  });

  group('AccessStatus.busy', () {
    test('é falso quando nada está a ser pedido', () {
      expect(AccessStatus.fromJson(accessJson()).busy, isFalse);
      expect(
        AccessStatus.fromJson(
          accessJson(tailscaleState: 'ok', domainState: 'error'),
        ).busy,
        isFalse,
      );
    });

    test('é verdadeiro com a Tailscale a pedir o certificado', () {
      expect(
        AccessStatus.fromJson(accessJson(tailscaleState: 'working')).busy,
        isTrue,
      );
    });

    test('é verdadeiro com o domínio a pedir o certificado', () {
      expect(
        AccessStatus.fromJson(accessJson(domainState: 'working')).busy,
        isTrue,
      );
    });
  });

  group('AccessRepository', () {
    test('status faz GET /admin/access', () async {
      final s = await repo.status();
      expect(api.requests.single.method, 'GET');
      expect(api.requests.single.path, '/admin/access');
      expect(s.httpsPort, 443);
    });

    test('setTailscale faz PUT /admin/access/tailscale com enabled', () async {
      api.responder = (_) async => accessJson(tailscaleEnabled: true);
      final s = await repo.setTailscale(true);
      final r = api.requests.single;
      expect([r.method, r.path], ['PUT', '/admin/access/tailscale']);
      expect(r.data, {'enabled': true});
      expect(s.tailscaleEnabled, isTrue);
      await repo.setTailscale(false);
      expect(api.requests.last.data, {'enabled': false});
    });

    test('setDomain faz PUT /admin/access/domain com os três campos', () async {
      api.responder = (_) async => accessJson(domain: 'cloud.exemplo.pt');
      final s = await repo.setDomain(
        domain: 'cloud.exemplo.pt',
        email: 'a@exemplo.pt',
        publicOnly: false,
      );
      final r = api.requests.single;
      expect([r.method, r.path], ['PUT', '/admin/access/domain']);
      expect(r.data, {
        'domain': 'cloud.exemplo.pt',
        'email': 'a@exemplo.pt',
        'publicOnly': false,
      });
      expect(s.domain, 'cloud.exemplo.pt');
    });

    test('removeDomain faz DELETE /admin/access/domain', () async {
      final s = await repo.removeDomain();
      final r = api.requests.single;
      expect([r.method, r.path], ['DELETE', '/admin/access/domain']);
      expect(s.domain, isNull);
    });

    test('update só envia o interruptor quando é só ele', () async {
      await repo.update(domainPublicOnly: false);
      final r = api.requests.single;
      expect([r.method, r.path], ['PATCH', '/admin/access']);
      expect(r.data, {'domainPublicOnly': false});
    });

    test('update só envia a porta quando é só ela', () async {
      await repo.update(httpsPort: 8443);
      expect(api.requests.single.data, {'httpsPort': 8443});
    });

    test('update envia os dois quando ambos são dados', () async {
      await repo.update(domainPublicOnly: true, httpsPort: 9000);
      expect(api.requests.single.data, {
        'domainPublicOnly': true,
        'httpsPort': 9000,
      });
    });

    test('propaga a ApiException do servidor', () async {
      const error = ApiException(
        code: 'ACCESS_DOMAIN_INVALID',
        message: 'Domínio inválido',
        statusCode: 400,
      );
      api.responder = (_) async => throw error;
      await expectLater(repo.status(), throwsA(error));
      await expectLater(
        repo.setDomain(domain: 'x', email: 'y', publicOnly: true),
        throwsA(error),
      );
      await expectLater(repo.setTailscale(true), throwsA(error));
      await expectLater(repo.removeDomain(), throwsA(error));
      await expectLater(repo.update(httpsPort: 1), throwsA(error));
    });
  });
}
