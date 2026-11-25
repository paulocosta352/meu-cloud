import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/core/api/server_settings.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_server_storage.dart';

void main() {
  group('normalize', () {
    test('acrescenta http:// e tira barras finais', () {
      expect(
        ServerSettings.normalize(' 100.116.60.28:3000// '),
        'http://100.116.60.28:3000',
      );
    });
    test('mantém https', () {
      expect(
        ServerSettings.normalize('https://cloud.exemplo.pt'),
        'https://cloud.exemplo.pt',
      );
    });
    test('rejeita vazio, esquemas estranhos e sem host', () {
      expect(ServerSettings.normalize('   '), isNull);
      expect(ServerSettings.normalize('ftp://x'), isNull);
      expect(ServerSettings.normalize('http://'), isNull);
    });
  });

  late FakeApiClient api;
  late FakeServerStorage storage;
  late ServerSettings settings;

  setUp(() {
    api = FakeApiClient();
    storage = FakeServerStorage();
    settings = ServerSettings(api, storage);
  });

  test('load usa o endereço guardado', () async {
    storage.url = 'http://guardado:3000';
    await settings.load();
    expect(api.baseUrl, 'http://guardado:3000');
  });

  test('load sem nada guardado mantém o endereço inicial', () async {
    await settings.load();
    expect(api.baseUrl, 'http://fake');
  });

  test('connect testa /health e guarda', () async {
    await settings.connect('http://novo:3000');
    expect(api.requests.single.path, '/health');
    expect(api.baseUrl, 'http://novo:3000');
    expect(storage.url, 'http://novo:3000');
  });

  test('connect ao mesmo endereço não faz pedido', () async {
    await settings.connect('http://fake');
    expect(api.requests, isEmpty);
  });

  test('connect aceita 503 (servidor ligado, disco em baixo)', () async {
    api.responder = (_) async =>
        throw const ApiException(code: 'X', message: 'm', statusCode: 503);
    await settings.connect('http://novo:3000');
    expect(storage.url, 'http://novo:3000');
  });

  test('connect sem resposta repõe o endereço anterior e não guarda', () async {
    api.responder = (_) async => throw ApiException.network();
    await expectLater(
      settings.connect('http://errado:3000'),
      throwsA(isA<ApiException>()),
    );
    expect(api.baseUrl, 'http://fake');
    expect(storage.url, isNull);
  });
}
