import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/api/api_client.dart';
import 'package:meu_cloud/features/links/links_repository.dart';
import 'package:meu_cloud/features/requests/requests_repository.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/request_json.dart';

/// Os links partilhados e os pedidos de ficheiros usam o endereço público (domínio ou
/// Tailscale com HTTPS) quando o servidor o tem, e o endereço normal quando não.
void main() {
  late FakeApiClient api;

  setUp(() => api = FakeApiClient()); // baseUrl http://fake

  ShareLink link() => ShareLink.fromJson({
    'id': 1,
    'token': '1.abc',
    'space': 'personal',
    'path': 'docs',
    'name': 'docs',
    'type': 'folder',
    'hasPassword': false,
    'expiresAt': null,
    'createdAt': '2025-03-04T10:00:00.000Z',
  });

  group('LinksRepository.urlOf', () {
    test('sem endereço público usa o endereço do servidor', () {
      expect(LinksRepository(api).urlOf(link()), 'http://fake/s/1.abc');
    });

    test('com endereço público usa-o', () {
      api.publicBaseUrl = 'https://cloud.exemplo.pt';
      expect(
        LinksRepository(api).urlOf(link()),
        'https://cloud.exemplo.pt/s/1.abc',
      );
    });

    test('o endereço público com porta mantém a porta', () {
      api.publicBaseUrl = 'https://cloud.exemplo.pt:8443';
      expect(
        LinksRepository(api).urlOf(link()),
        'https://cloud.exemplo.pt:8443/s/1.abc',
      );
    });

    test('acompanha uma mudança do endereço público depois de criado', () {
      final repo = LinksRepository(api);
      expect(repo.urlOf(link()), startsWith('http://fake/'));
      api.publicBaseUrl = 'https://srv.tail1234.ts.net';
      expect(repo.urlOf(link()), startsWith('https://srv.tail1234.ts.net/'));
    });
  });

  group('FileRequestsRepository.urlOf', () {
    test('sem endereço público usa o endereço do servidor', () {
      final r = FileRequest.fromJson(requestJson(id: 5));
      expect(FileRequestsRepository(api).urlOf(r), 'http://fake/r/5.abc');
    });

    test('com endereço público usa-o', () {
      api.publicBaseUrl = 'https://cloud.exemplo.pt';
      final r = FileRequest.fromJson(requestJson(id: 5));
      expect(
        FileRequestsRepository(api).urlOf(r),
        'https://cloud.exemplo.pt/r/5.abc',
      );
    });
  });

  test('o repositório usa o shareBaseUrl do ApiClient verdadeiro', () {
    final ApiClient real = ApiClient(baseUrl: 'http://192.168.1.10:3000')
      ..publicBaseUrl = 'https://cloud.exemplo.pt';
    expect(
      LinksRepository(real).urlOf(link()),
      'https://cloud.exemplo.pt/s/1.abc',
    );
    expect(
      FileRequestsRepository(real)
          .urlOf(FileRequest.fromJson(requestJson(id: 2))),
      'https://cloud.exemplo.pt/r/2.abc',
    );
  });
}
