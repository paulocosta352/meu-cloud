import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/api/api_client.dart';
import 'package:meu_cloud/core/api/api_exception.dart';

/// O Dio do ApiClient é privado (não dá para trocar o HttpClientAdapter),
/// por isso usamos um servidor HTTP local em loopback, sem rede externa.
void main() {
  late HttpServer server;
  late ApiClient client;
  late HttpRequest lastRequest;
  late String lastBody;
  late void Function(HttpResponse res) handler;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      lastRequest = req;
      lastBody = await utf8.decoder.bind(req).join();
      handler(req.response);
      await req.response.close();
    });
    client = ApiClient(baseUrl: 'http://127.0.0.1:${server.port}');
  });

  tearDown(() => server.close(force: true));

  void respondJson(int status, Object body) {
    handler = (res) {
      res.statusCode = status;
      res.headers.contentType = ContentType.json;
      res.write(jsonEncode(body));
    };
  }

  test('GET devolve o JSON e usa o prefixo /api/v1 e a query', () async {
    respondJson(200, {'ok': true});
    final data = await client.get('/files', query: {'space': 'personal'});
    expect(data, {'ok': true});
    expect(lastRequest.method, 'GET');
    expect(lastRequest.uri.path, '/api/v1/files');
    expect(lastRequest.uri.queryParameters, {'space': 'personal'});
  });

  test('não envia Authorization sem token', () async {
    respondJson(200, {});
    await client.get('/x');
    expect(lastRequest.headers.value('authorization'), isNull);
  });

  test('envia Authorization Bearer depois de definir o token', () async {
    respondJson(200, {});
    client.token = 'abc';
    await client.get('/x');
    expect(lastRequest.headers.value('authorization'), 'Bearer abc');
  });

  test('deixa de enviar Authorization depois de token = null', () async {
    respondJson(200, {});
    client.token = 'abc';
    client.token = null;
    await client.get('/x');
    expect(lastRequest.headers.value('authorization'), isNull);
  });

  test('POST envia o corpo em JSON', () async {
    respondJson(200, {});
    await client.post('/auth/login', data: {'username': 'u'});
    expect(lastRequest.method, 'POST');
    expect(jsonDecode(lastBody), {'username': 'u'});
  });

  test('resposta 204 sem corpo devolve mapa vazio', () async {
    handler = (res) => res.statusCode = 204;
    final data = await client.delete('/files', query: {'path': 'a'});
    expect(data, isEmpty);
    expect(lastRequest.method, 'DELETE');
  });

  test('erro com JSON do servidor é convertido em ApiException', () async {
    respondJson(401, {
      'error': {'code': 'UNAUTHENTICATED', 'message': 'Sessão inválida'},
    });
    await expectLater(
      client.get('/auth/me'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.code, 'code', 'UNAUTHENTICATED')
            .having((e) => e.message, 'message', 'Sessão inválida')
            .having((e) => e.statusCode, 'statusCode', 401),
      ),
    );
  });

  test('erro sem JSON dá UNKNOWN_ERROR com o statusCode', () async {
    handler = (res) {
      res.statusCode = 502;
      res.write('Bad Gateway');
    };
    await expectLater(
      client.get('/x'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.code, 'code', 'UNKNOWN_ERROR')
            .having((e) => e.statusCode, 'statusCode', 502),
      ),
    );
  });

  test('servidor inacessível dá NETWORK_ERROR', () async {
    final port = server.port;
    await server.close(force: true);
    final offline = ApiClient(baseUrl: 'http://127.0.0.1:$port');
    await expectLater(
      offline.get('/x'),
      throwsA(
        isA<ApiException>().having((e) => e.code, 'code', 'NETWORK_ERROR'),
      ),
    );
  });
}
