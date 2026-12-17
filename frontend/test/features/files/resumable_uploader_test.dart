import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/files/file_entry.dart';
import 'package:meu_cloud/features/files/resumable_uploader.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_browser_files.dart';

/// Fake resumable upload server: stores each upload's offset.
class _FakeUploadServer {
  _FakeUploadServer(this.api, {this.chunkSize = 4}) {
    api.responder = handle;
  }

  final FakeApiClient api;
  final int chunkSize;
  final sizes = <String, int>{};
  final offsets = <String, int>{};
  var nextId = 0;

  /// Failures to inject on the next PATCH (in order).
  final patchFailures = <ApiException>[];

  /// How many bytes of the chunk "arrive" before a network failure.
  int bytesBeforeFailure = 0;

  Future<Map<String, dynamic>> handle(RecordedRequest r) async {
    if (r.method == 'POST' && r.path == '/uploads') {
      final id = 'u${nextId++}';
      sizes[id] = (r.data! as Map)['size'] as int;
      offsets[id] = 0;
      return {'id': id, 'offset': 0, 'chunkSize': chunkSize};
    }
    final id = r.path.split('/').last;
    if (r.method == 'GET') {
      if (!sizes.containsKey(id)) {
        throw const ApiException(
          code: 'UPLOAD_NOT_FOUND',
          message: 'Envio não encontrado',
          statusCode: 404,
        );
      }
      return {'offset': offsets[id], 'size': sizes[id], 'chunkSize': chunkSize};
    }
    if (r.method == 'DELETE') return {};
    if (r.method == 'PATCH') {
      final offset = r.query!['offset'] as int;
      if (offset != offsets[id]) {
        throw ApiException(
          code: 'UPLOAD_CONFLICT',
          message: 'conflito',
          statusCode: 409,
        );
      }
      if (patchFailures.isNotEmpty) {
        offsets[id] = offsets[id]! + bytesBeforeFailure; // part arrived
        throw patchFailures.removeAt(0);
      }
      offsets[id] = offsets[id]! + (r.data! as int);
      return {'offset': offsets[id], 'done': offsets[id] == sizes[id]};
    }
    throw StateError('pedido inesperado ${r.method} ${r.path}');
  }
}

void main() {
  late Directory tmp;
  late FakeApiClient api;
  late List<Duration> waits;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('meu-cloud-up-');
    api = FakeApiClient();
    waits = [];
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  XFile file(String name, String content) {
    final f = File('${tmp.path}${Platform.pathSeparator}$name')
      ..writeAsStringSync(content);
    return XFile(f.path, name: name);
  }

  ResumableUploader uploader({int maxRetries = 8}) => ResumableUploader(
    api,
    maxRetries: maxRetries,
    delay: (d) async => waits.add(d), // no real waits
  );

  List<RecordedRequest> patches() =>
      api.requests.where((r) => r.method == 'PATCH').toList();

  test('cria o envio e manda os pedaços pela ordem certa', () async {
    _FakeUploadServer(api);
    await uploader().upload(
      space: Space.shared,
      folder: 'docs',
      files: [file('a.txt', '0123456789')],
    );
    final create = api.requests.first;
    expect(create.path, '/uploads');
    expect(create.query, {'space': 'shared'});
    expect(create.data, {'path': 'docs', 'name': 'a.txt', 'size': 10});
    expect(patches().map((r) => r.query), [
      {'offset': 0, 'length': 4},
      {'offset': 4, 'length': 4},
      {'offset': 8, 'length': 2},
    ]);
    expect(patches().map((r) => r.data), [4, 4, 2]);
  });

  test('ficheiro vazio: um pedaço vazio conclui', () async {
    _FakeUploadServer(api);
    await uploader().upload(
      space: Space.personal,
      folder: '',
      files: [file('v.txt', '')],
    );
    expect(patches().single.query, {'offset': 0, 'length': 0});
  });

  test('progresso soma todos os ficheiros', () async {
    _FakeUploadServer(api);
    final progress = <(int, int)>[];
    await uploader().upload(
      space: Space.personal,
      folder: '',
      files: [file('a', 'aaaaa'), file('b', 'bbb')],
      onBytes: (d, t) => progress.add((d, t)),
    );
    expect(progress.last, (8, 8));
    expect(progress.every((p) => p.$2 == 8), isTrue);
    expect(progress.map((p) => p.$1), containsAllInOrder([4, 5, 8]));
  });

  test('falha de rede a meio: pergunta quanto chegou e continua daí', () async {
    final server = _FakeUploadServer(api, chunkSize: 6)
      ..patchFailures.add(ApiException.network())
      ..bytesBeforeFailure = 2; // only 2 bytes of the 1st chunk arrived
    await uploader().upload(
      space: Space.personal,
      folder: '',
      files: [file('a', 'abcdefgh')],
    );
    expect(waits, [const Duration(seconds: 1)]);
    expect(api.requests.where((r) => r.method == 'GET'), hasLength(1));
    // Resumed from byte 2, not 0.
    expect(patches().map((r) => r.query!['offset']), [0, 2]);
    expect(server.offsets['u0'], 8);
  });

  test('espera cada vez mais entre tentativas (1, 2, 4 s...)', () async {
    _FakeUploadServer(api).patchFailures.addAll([
      ApiException.network(),
      ApiException.network(),
      ApiException.network(),
    ]);
    await uploader().upload(
      space: Space.personal,
      folder: '',
      files: [file('a', 'abc')],
    );
    expect(waits, const [
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 4),
    ]);
  });

  test('erros 5xx também se tentam outra vez', () async {
    _FakeUploadServer(api).patchFailures.add(
      const ApiException(code: 'INTERNAL_ERROR', message: 'x', statusCode: 500),
    );
    await uploader().upload(
      space: Space.personal,
      folder: '',
      files: [file('a', 'abc')],
    );
    expect(waits, hasLength(1));
  });

  test(
    'desiste depois de demasiadas falhas seguidas e cancela o envio',
    () async {
      final server = _FakeUploadServer(api);
      server.patchFailures.addAll(
        List.generate(5, (_) => ApiException.network()),
      );
      await expectLater(
        uploader(
          maxRetries: 3,
        ).upload(space: Space.personal, folder: '', files: [file('a', 'abc')]),
        throwsA(isA<ApiException>()),
      );
      expect(waits, hasLength(3));
      expect(api.requests.last.method, 'DELETE');
    },
  );

  test('erro definitivo (ex.: quota) não tenta outra vez e cancela', () async {
    _FakeUploadServer(api).patchFailures.add(
      const ApiException(
        code: 'QUOTA_EXCEEDED',
        message: 'Sem espaço',
        statusCode: 413,
      ),
    );
    await expectLater(
      uploader().upload(
        space: Space.personal,
        folder: '',
        files: [file('a', 'abc')],
      ),
      throwsA(
        isA<ApiException>().having((e) => e.code, 'code', 'QUOTA_EXCEEDED'),
      ),
    );
    expect(waits, isEmpty);
    expect(api.requests.last.method, 'DELETE');
  });

  test('erro ao criar (ex.: quota) é propagado sem enviar pedaços', () async {
    api.responder = (_) async => throw const ApiException(
      code: 'QUOTA_EXCEEDED',
      message: 'Sem espaço',
      statusCode: 413,
    );
    await expectLater(
      uploader().upload(
        space: Space.personal,
        folder: '',
        files: [file('a', 'abc')],
      ),
      throwsA(isA<ApiException>()),
    );
    expect(patches(), isEmpty);
  });

  test('backoff fica nos 30 s', () {
    expect(ResumableUploader.backoff(1), const Duration(seconds: 1));
    expect(ResumableUploader.backoff(5), const Duration(seconds: 16));
    expect(ResumableUploader.backoff(6), const Duration(seconds: 30));
    expect(ResumableUploader.backoff(20), const Duration(seconds: 30));
  });

  group('uploadItems (enviar pastas)', () {
    List<Map<dynamic, dynamic>> created() => [
      for (final r in api.requests)
        if (r.method == 'POST' && r.path == '/uploads') r.data! as Map,
    ];

    test('cada ficheiro vai para a sua subpasta dentro do destino', () async {
      _FakeUploadServer(api);
      final report = await uploader().uploadItems(
        space: Space.personal,
        folder: 'docs',
        items: [
          UploadItem.fromLocalFile(memFile('Fotos/a.jpg', 'aa')),
          UploadItem.fromLocalFile(memFile('Fotos/2024/b.jpg', 'bbb')),
          UploadItem.fromLocalFile(memFile('solto.txt', 'c')),
        ],
      );
      expect(created().map((d) => d['path']), [
        'docs/Fotos',
        'docs/Fotos/2024',
        'docs',
      ]);
      expect(created().map((d) => d['name']), ['a.jpg', 'b.jpg', 'solto.txt']);
      expect(report.uploaded, 3);
      expect(report.failures, isEmpty);
    });

    test('na raiz do espaço, o caminho é só a subpasta', () async {
      _FakeUploadServer(api);
      await uploader().uploadItems(
        space: Space.shared,
        folder: '',
        items: [UploadItem.fromLocalFile(memFile('Fotos/a.jpg', 'x'))],
      );
      expect(created().single['path'], 'Fotos');
      expect(api.requests.first.query, {'space': 'shared'});
    });

    test(
      'um ficheiro com problema não impede os outros; fica no relatório',
      () async {
        final server = _FakeUploadServer(api);
        final normal = api.responder;
        api.responder = (r) async {
          if (r.method == 'POST' && (r.data! as Map)['name'] == 'con.txt') {
            throw const ApiException(
              code: 'INVALID_NAME',
              message: 'Nome inválido',
              statusCode: 400,
            );
          }
          return normal(r);
        };
        var done = 0;
        final report = await uploader().uploadItems(
          space: Space.personal,
          folder: '',
          items: [
            UploadItem.fromLocalFile(memFile('p/a.txt', 'a')),
            UploadItem.fromLocalFile(memFile('p/con.txt', 'b')),
            UploadItem.fromLocalFile(memFile('p/c.txt', 'c')),
          ],
          onFileUploaded: () => done++,
        );
        expect(report.uploaded, 2);
        expect(done, 2);
        expect(report.failures.single.path, 'p/con.txt');
        expect(report.failures.single.message, 'Nome inválido');
        expect(server.offsets.length, 2);
      },
    );

    test(
      'falta de espaço pára tudo (não vale a pena tentar os seguintes)',
      () async {
        _FakeUploadServer(api);
        final normal = api.responder;
        var creates = 0;
        api.responder = (r) async {
          if (r.method == 'POST' && ++creates == 2) {
            throw const ApiException(
              code: 'QUOTA_EXCEEDED',
              message: 'Sem espaço',
              statusCode: 413,
            );
          }
          return normal(r);
        };
        var done = 0;
        await expectLater(
          uploader().uploadItems(
            space: Space.personal,
            folder: '',
            items: [
              UploadItem.fromLocalFile(memFile('a', 'a')),
              UploadItem.fromLocalFile(memFile('b', 'b')),
              UploadItem.fromLocalFile(memFile('c', 'c')),
            ],
            onFileUploaded: () => done++,
          ),
          throwsA(
            isA<ApiException>().having((e) => e.code, 'code', 'QUOTA_EXCEEDED'),
          ),
        );
        expect(done, 1); // the first one was uploaded
        expect(creates, 2); // the third wasn't even attempted
      },
    );

    test('UploadItem: relativePath e leitura por bocados', () async {
      final item = UploadItem.fromLocalFile(memFile('a/b/c.txt', 'abcdef'));
      expect(item.relativePath, 'a/b/c.txt');
      expect(item.size, 6);
      expect(await item.openRead(2, 5).first, 'cde'.codeUnits);
      const solto = UploadItem(name: 'x', size: 0, openRead: _noBytes);
      expect(solto.relativePath, 'x');
    });
  });

  group('uploadFile (retomar um envio guardado)', () {
    UploadItem item(String content) =>
        UploadItem.fromLocalFile(memFile('v.mp4', content));

    test(
      'com o id de um envio a meio, continua do offset do servidor',
      () async {
        final server = _FakeUploadServer(api);
        server.sizes['velho'] = 6;
        server.offsets['velho'] = 4;
        final sent = <int>[];
        String? created;
        await uploader().uploadFile(
          space: Space.personal,
          folder: 'f',
          item: item('abcdef'),
          resumeId: 'velho',
          onCreated: (id) => created = id,
          onBytes: sent.add,
        );
        expect(created, isNull); // didn't create another
        expect(api.requests.where((r) => r.method == 'POST'), isEmpty);
        final patch = api.requests.singleWhere((r) => r.method == 'PATCH');
        expect(patch.query, {'offset': 4, 'length': 2});
        expect(server.offsets['velho'], 6);
        expect(sent.first, 4);
        expect(sent.last, 6);
      },
    );

    test(
      'envio que o servidor já esqueceu: cria um novo e avisa o id',
      () async {
        _FakeUploadServer(api);
        final ids = <String>[];
        await uploader().uploadFile(
          space: Space.personal,
          folder: 'f',
          item: item('abc'),
          resumeId: 'expirado',
          onCreated: ids.add,
        );
        expect(ids, ['u0']);
        expect(api.requests.where((r) => r.method == 'POST'), hasLength(1));
      },
    );

    test(
      'o ficheiro mudou de tamanho: cancela o antigo e começa de novo',
      () async {
        final server = _FakeUploadServer(api);
        server.sizes['velho'] = 99;
        server.offsets['velho'] = 10;
        await uploader().uploadFile(
          space: Space.personal,
          folder: 'f',
          item: item('abc'),
          resumeId: 'velho',
        );
        expect(api.requests.map((r) => '${r.method} ${r.path}').take(3), [
          'GET /uploads/velho',
          'DELETE /uploads/velho',
          'POST /uploads',
        ]);
      },
    );

    test('cancelOnGiveUp: false — desistir por falta de rede deixa o envio '
        'no servidor', () async {
      final server = _FakeUploadServer(api);
      server.patchFailures.addAll(
        List.generate(3, (_) => ApiException.network()),
      );
      await expectLater(
        uploader(maxRetries: 1).uploadFile(
          space: Space.personal,
          folder: 'f',
          item: item('abc'),
          cancelOnGiveUp: false,
        ),
        throwsA(isA<ApiException>()),
      );
      expect(api.requests.where((r) => r.method == 'DELETE'), isEmpty);
    });
  });

  group('replace (substituir ficheiros)', () {
    UploadItem item({bool replace = false}) {
      final base = UploadItem.fromLocalFile(memFile('v.txt', 'abc'));
      return replace ? base.replacing() : base;
    }

    test('UploadItem.replacing() mantém tudo e liga o replace', () {
      final original = UploadItem(
        name: 'a.txt',
        size: 5,
        openRead: _noBytes,
        folder: 'docs',
      );
      expect(original.replace, isFalse);
      final replaced = original.replacing();
      expect(replaced.replace, isTrue);
      expect(replaced.name, 'a.txt');
      expect(replaced.size, 5);
      expect(replaced.folder, 'docs');
      expect(replaced.relativePath, 'docs/a.txt');
      expect(replaced.openRead, same(original.openRead));
      // The original doesn't change.
      expect(original.replace, isFalse);
    });

    test('o POST /uploads leva replace:true quando pedido', () async {
      _FakeUploadServer(api);
      await uploader().uploadFile(
        space: Space.personal,
        folder: 'docs',
        item: item(replace: true),
      );
      expect(api.requests.first.data, {
        'path': 'docs',
        'name': 'v.txt',
        'size': 3,
        'replace': true,
      });
    });

    test('sem pedir, o POST /uploads não leva o campo replace', () async {
      _FakeUploadServer(api);
      await uploader().uploadFile(
        space: Space.personal,
        folder: 'docs',
        item: item(),
      );
      expect((api.requests.first.data! as Map).containsKey('replace'), isFalse);
    });
  });
}

Stream<List<int>> _noBytes(int start, int end) => const Stream.empty();
