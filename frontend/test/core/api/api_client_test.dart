import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/api/api_client.dart';
import 'package:meu_cloud/core/api/api_exception.dart';

/// ApiClient's Dio is private (its HttpClientAdapter can't be swapped),
/// so we use a local loopback HTTP server, with no external network.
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

  test('GET envia os cabeçalhos extra', () async {
    respondJson(200, {});
    await client.get('/setup/disks', headers: {'x-setup-code': 'ABCD-2345'});
    expect(lastRequest.headers.value('x-setup-code'), 'ABCD-2345');
  });

  test('POST envia os cabeçalhos extra', () async {
    respondJson(200, {});
    await client.post(
      '/setup/storage',
      data: {'path': '/x'},
      headers: {'x-setup-code': 'ABCD-2345'},
    );
    expect(lastRequest.headers.value('x-setup-code'), 'ABCD-2345');
    expect(jsonDecode(lastBody), {'path': '/x'});
  });

  test(
    'cabeçalhos extra juntam-se ao Authorization, sem o substituir',
    () async {
      respondJson(200, {});
      client.token = 'abc';
      await client.get('/x', headers: {'x-setup-code': 'K'});
      expect(lastRequest.headers.value('authorization'), 'Bearer abc');
      expect(lastRequest.headers.value('x-setup-code'), 'K');
    },
  );

  test('sem cabeçalhos extra não envia x-setup-code', () async {
    respondJson(200, {});
    await client.get('/x');
    expect(lastRequest.headers.value('x-setup-code'), isNull);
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

  group('putStream', () {
    Stream<List<int>> pieces(List<String> parts) =>
        Stream.fromIterable([for (final p in parts) utf8.encode(p)]);

    test('faz PUT à rota com o corpo todo, na ordem dos pedaços', () async {
      respondJson(200, {'id': 'x'});
      final data = await client.putStream(
        '/vault/blobs/abc',
        pieces(['olá ', 'cofre ', 'grande']),
        utf8.encode('olá cofre grande').length,
      );
      expect(data, {'id': 'x'});
      expect(lastRequest.method, 'PUT');
      expect(lastRequest.uri.path, '/api/v1/vault/blobs/abc');
      expect(lastBody, 'olá cofre grande');
    });

    test('envia octet-stream e o Content-Length indicado', () async {
      respondJson(200, {});
      await client.putStream('/vault/blobs/abc', pieces(['12345', '678']), 8);
      expect(
        lastRequest.headers.contentType?.mimeType,
        'application/octet-stream',
      );
      expect(lastRequest.contentLength, 8);
    });

    test('um corpo vazio envia Content-Length 0', () async {
      respondJson(200, {});
      await client.putStream('/vault/blobs/abc', const Stream.empty(), 0);
      expect(lastRequest.contentLength, 0);
      expect(lastBody, isEmpty);
    });

    test('envia o Authorization Bearer', () async {
      respondJson(200, {});
      client.token = 'abc';
      await client.putStream('/vault/blobs/abc', pieces(['x']), 1);
      expect(lastRequest.headers.value('authorization'), 'Bearer abc');
    });

    test('um erro do servidor (413) vira ApiException', () async {
      respondJson(413, {
        'error': {'code': 'FILE_TOO_LARGE', 'message': 'Demasiado grande'},
      });
      await expectLater(
        client.putStream('/vault/blobs/abc', pieces(['x']), 1),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'FILE_TOO_LARGE')
              .having((e) => e.statusCode, 'statusCode', 413),
        ),
      );
    });

    test('putBytes envia os mesmos cabeçalhos com os bytes dados', () async {
      respondJson(200, {});
      await client.putBytes('/vault/blobs/abc', Uint8List.fromList([65, 66]));
      expect(lastRequest.method, 'PUT');
      expect(lastRequest.contentLength, 2);
      expect(lastBody, 'AB');
    });
  });

  group('download', () {
    late Directory tmp;
    late String savePath;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('meu_cloud_download_');
      savePath = '${tmp.path}${Platform.pathSeparator}a.bin';
    });

    tearDown(() => tmp.delete(recursive: true));

    void respondBytes(List<int> bytes) {
      handler = (res) {
        res.statusCode = 200;
        res.headers.contentType = ContentType.binary;
        res.contentLength = bytes.length;
        res.add(bytes);
      };
    }

    test('escreve o conteúdo recebido em savePath', () async {
      respondBytes([1, 2, 3, 4]);
      await client.download('/files/download', savePath: savePath);
      expect(await File(savePath).readAsBytes(), [1, 2, 3, 4]);
    });

    test('faz GET a /api/v1 com o caminho e a query', () async {
      respondBytes([1]);
      await client.download(
        '/files/download',
        savePath: savePath,
        query: {'space': 'shared', 'path': 'docs/a.bin'},
      );
      expect(lastRequest.method, 'GET');
      expect(lastRequest.uri.path, '/api/v1/files/download');
      expect(lastRequest.uri.queryParameters, {
        'space': 'shared',
        'path': 'docs/a.bin',
      });
    });

    test('envia Authorization Bearer quando há token', () async {
      respondBytes([1]);
      client.token = 'abc';
      await client.download('/files/download', savePath: savePath);
      expect(lastRequest.headers.value('authorization'), 'Bearer abc');
    });

    test('chama onProgress e termina com recebido igual ao total', () async {
      respondBytes(List.filled(1000, 7));
      final calls = <(int, int)>[];
      await client.download(
        '/files/download',
        savePath: savePath,
        onProgress: (r, t) => calls.add((r, t)),
      );
      expect(calls, isNotEmpty);
      expect(calls.last, (1000, 1000));
    });

    test('erro HTTP é convertido em ApiException com o statusCode', () async {
      respondJson(404, {
        'error': {'code': 'NOT_FOUND', 'message': 'Não existe'},
      });
      await expectLater(
        client.download('/files/download', savePath: savePath),
        throwsA(
          isA<ApiException>().having((e) => e.statusCode, 'statusCode', 404),
        ),
      );
    });

    test(
      'erro HTTP com JSON mantém o código e a mensagem do servidor',
      () async {
        respondJson(404, {
          'error': {'code': 'NOT_FOUND', 'message': 'Não existe'},
        });
        await expectLater(
          client.download('/files/download', savePath: savePath),
          throwsA(
            isA<ApiException>()
                .having((e) => e.code, 'code', 'NOT_FOUND')
                .having((e) => e.message, 'message', 'Não existe'),
          ),
        );
      },
    );

    test('servidor inacessível dá NETWORK_ERROR', () async {
      await server.close(force: true);
      await expectLater(
        client.download('/files/download', savePath: savePath),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'NETWORK_ERROR'),
        ),
      );
    });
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
          files: [XFile(a)],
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
      await client.upload('/files/upload', files: [XFile(a)]);
      expect(lastRequest.headers.value('authorization'), 'Bearer xyz');
    });

    test('envia um campo file por ficheiro com o nome e o conteúdo', () async {
      respondJson(200, {});
      await client.upload('/files/upload', files: [XFile(a), XFile(b)]);
      final fields = RegExp(r'name="file"; filename="([^"]+)"')
          .allMatches(lastBody)
          .map((m) => m.group(1))
          .toList();
      expect(fields, ['a.txt', 'foto.jpg']);
      expect(lastBody, contains('conteudo-a'));
      expect(lastBody, contains('conteudo-b'));
    });

    test('envia o conteúdo de ficheiros em memória (XFile.fromData)', () async {
      respondJson(200, {});
      await client.upload(
        '/files/upload',
        files: [
          XFile.fromData(
            Uint8List.fromList(utf8.encode('dados-do-browser')),
            name: 'web.txt',
          ),
        ],
      );
      // Outside the browser XFile.fromData ignores the name; only the content is checked.
      expect(lastBody, contains('name="file"'));
      expect(lastBody, contains('dados-do-browser'));
    });

    test('ficheiro vazio é enviado com conteúdo vazio', () async {
      final vazio = '${tmp.path}${Platform.pathSeparator}vazio.txt';
      await File(vazio).writeAsString('');
      respondJson(200, {});
      await client.upload('/files/upload', files: [XFile(vazio)]);
      expect(lastBody, contains('filename="vazio.txt"'));
    });

    test('chama onProgress e termina com enviado igual ao total', () async {
      respondJson(200, {});
      final calls = <(int, int)>[];
      await client.upload(
        '/files/upload',
        files: [XFile(a)],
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
        client.upload('/files/upload', files: [XFile(a)]),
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

  group('língua das mensagens (Accept-Language)', () {
    test('não envia o cabeçalho enquanto a língua não for definida', () async {
      respondJson(200, {});
      await client.get('/x');
      expect(lastRequest.headers.value('accept-language'), isNull);
    });

    test('envia o código da língua definida em todos os pedidos', () async {
      respondJson(200, {});
      client.language = 'en';
      await client.get('/x');
      expect(lastRequest.headers.value('accept-language'), 'en');
      await client.post('/y', data: {'a': 1});
      expect(lastRequest.headers.value('accept-language'), 'en');
    });

    test('mudar de língua em execução aplica-se ao pedido seguinte', () async {
      respondJson(200, {});
      client.language = 'en';
      await client.get('/x');
      client.language = 'pt';
      await client.get('/x');
      expect(lastRequest.headers.value('accept-language'), 'pt');
    });

    test('a mensagem de erro do servidor chega tal como veio', () async {
      client.language = 'en';
      respondJson(401, {
        'error': {
          'code': 'INVALID_CURRENT_PASSWORD',
          'message': 'Your current password is wrong',
        },
      });
      await expectLater(
        client.post('/auth/delete-account', data: {'currentPassword': 'x'}),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'INVALID_CURRENT_PASSWORD')
              .having(
                (e) => e.message,
                'message',
                'Your current password is wrong',
              ),
        ),
      );
    });
  });
}
