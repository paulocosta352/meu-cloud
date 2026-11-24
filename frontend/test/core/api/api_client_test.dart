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

  group('upload', () {
    late Directory tmp;
    late String a;
    late String b;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('meu_cloud_upload_');
      a = '${tmp.path}${Platform.pathSeparator}a.txt';
      b = '${tmp.path}${Platform.pathSeparator}foto.jpg';
      await File(a).writeAsString('conteudo-a');
      await File(b).writeAsString('conteudo-b');
    });

    tearDown(() => tmp.delete(recursive: true));

    test(
      'envia multipart/form-data para /api/v1/files/upload com a query',
      () async {
        respondJson(200, {'ok': true});
        final data = await client.upload(
          '/files/upload',
          filePaths: [a],
          query: {'space': 'shared', 'path': 'docs'},
        );
        expect(data, {'ok': true});
        expect(lastRequest.method, 'POST');
        expect(lastRequest.uri.path, '/api/v1/files/upload');
        expect(lastRequest.uri.queryParameters, {
          'space': 'shared',
          'path': 'docs',
        });
        expect(
          lastRequest.headers.contentType?.mimeType,
          'multipart/form-data',
        );
      },
    );

    test('envia Authorization Bearer quando há token', () async {
      respondJson(200, {});
      client.token = 'xyz';
      await client.upload('/files/upload', filePaths: [a]);
      expect(lastRequest.headers.value('authorization'), 'Bearer xyz');
    });

    test('envia um campo file por ficheiro com o nome e o conteúdo', () async {
      respondJson(200, {});
      await client.upload('/files/upload', filePaths: [a, b]);
      final fields = RegExp(r'name="file"; filename="([^"]+)"')
          .allMatches(lastBody)
          .map((m) => m.group(1))
          .toList();
      expect(fields, ['a.txt', 'foto.jpg']);
      expect(lastBody, contains('conteudo-a'));
      expect(lastBody, contains('conteudo-b'));
    });

    test('chama onProgress e termina com enviado igual ao total', () async {
      respondJson(200, {});
      final calls = <(int, int)>[];
      await client.upload(
        '/files/upload',
        filePaths: [a],
        onProgress: (sent, total) => calls.add((sent, total)),
      );
      expect(calls, isNotEmpty);
      final (sent, total) = calls.last;
      expect(total, greaterThan(0));
      expect(sent, total);
    });

    test('erro com JSON do servidor é convertido em ApiException', () async {
      respondJson(413, {
        'error': {
          'code': 'FILE_TOO_LARGE',
          'message': 'Ficheiro grande demais',
        },
      });
      await expectLater(
        client.upload('/files/upload', filePaths: [a]),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'FILE_TOO_LARGE')
              .having((e) => e.message, 'message', 'Ficheiro grande demais')
              .having((e) => e.statusCode, 'statusCode', 413),
        ),
      );
    });
  });

  group('authHeaders', () {
    test('está vazio sem token', () {
      expect(client.authHeaders, isEmpty);
    });

    test('tem Authorization Bearer com token', () {
      client.token = 'abc';
      expect(client.authHeaders, {'Authorization': 'Bearer abc'});
    });

    test('volta a ficar vazio depois de token = null', () {
      client.token = 'abc';
      client.token = null;
      expect(client.authHeaders, isEmpty);
    });
  });

  group('uri', () {
    test('junta o baseUrl, o prefixo /api/v1 e o caminho', () {
      final u = client.uri('/files/view');
      expect(u.toString(), 'http://127.0.0.1:${server.port}/api/v1/files/view');
      expect(u.hasQuery, isFalse);
    });

    test('codifica os parâmetros da query', () {
      final u = client.uri(
        '/files/view',
        query: {'space': 'personal', 'path': 'férias 2026/a&b.jpg'},
      );
      expect(u.path, '/api/v1/files/view');
      expect(u.queryParameters, {
        'space': 'personal',
        'path': 'férias 2026/a&b.jpg',
      });
      expect(u.query, isNot(contains(' ')));
      expect(u.query, contains('a%26b.jpg'));
    });
  });
}
