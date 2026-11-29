import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/api/api_client.dart';

void main() {
  late ApiClient client;

  setUp(() => client = ApiClient(baseUrl: 'http://192.168.1.10:3000'));

  group('ApiClient.shareBaseUrl', () {
    test('sem endereço público usa o endereço do servidor', () {
      expect(client.publicBaseUrl, isNull);
      expect(client.shareBaseUrl, 'http://192.168.1.10:3000');
    });

    test('com endereço público usa-o', () {
      client.publicBaseUrl = 'https://cloud.exemplo.pt';
      expect(client.shareBaseUrl, 'https://cloud.exemplo.pt');
    });

    test('o endereço público não muda o endereço usado nos pedidos', () {
      client.publicBaseUrl = 'https://cloud.exemplo.pt';
      expect(client.baseUrl, 'http://192.168.1.10:3000');
      expect(
        client.uri('/files').toString(),
        'http://192.168.1.10:3000/api/v1/files',
      );
    });

    test(
      'voltar a null (ex.: o servidor deixou de ter domínio) volta ao normal',
      () {
        client.publicBaseUrl = 'https://cloud.exemplo.pt';
        client.publicBaseUrl = null;
        expect(client.shareBaseUrl, 'http://192.168.1.10:3000');
      },
    );

    test('acompanha a mudança do endereço do servidor', () {
      client.baseUrl = 'http://10.0.0.5:3000';
      expect(client.shareBaseUrl, 'http://10.0.0.5:3000');
    });
  });
}
