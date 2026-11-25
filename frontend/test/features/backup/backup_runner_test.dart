import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/backup/backup_runner.dart';
import 'package:meu_cloud/features/backup/backup_settings.dart';
import 'package:meu_cloud/features/backup/media_library.dart';
import 'package:meu_cloud/features/files/resumable_uploader.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_backup.dart';

/// Servidor falso: conta, listagem de pastas e envios retomáveis.
class _Server {
  _Server(this.api) {
    api.responder = handle;
  }

  final FakeApiClient api;
  int userId = 1;

  /// Ficheiros que já existem: pasta -> nome -> tamanho.
  final files = <String, Map<String, int>>{};
  final sizes = <String, int>{};
  final offsets = <String, int>{};
  var nextId = 0;

  /// Erro a lançar ao criar o envio de um ficheiro com este nome.
  final createErrors = <String, ApiException>{};

  /// Erro a lançar em todos os PATCH (ex.: rede em baixo), depois de [bytesBeforeFailure].
  ApiException? patchError;
  int bytesBeforeFailure = 0;

  ApiException? meError;

  /// Envios criados com sucesso (dados do POST /uploads).
  List<Map<dynamic, dynamic>> get created => [
    for (final r in api.requests)
      if (r.method == 'POST' &&
          r.path == '/uploads' &&
          !createErrors.containsKey((r.data! as Map)['name']))
        r.data! as Map,
  ];
  List<RecordedRequest> get patches =>
      api.requests.where((r) => r.method == 'PATCH').toList();

  Future<Map<String, dynamic>> handle(RecordedRequest r) async {
    if (r.path == '/auth/me') {
      if (meError != null) throw meError!;
      return {
        'user': {'id': userId, 'username': 'paulo', 'role': 'user'},
      };
    }
    if (r.method == 'GET' && r.path == '/files') {
      final folder = files[r.query!['path']];
      if (folder == null) {
        throw const ApiException(
          code: 'FILE_NOT_FOUND',
          message: 'não existe',
          statusCode: 404,
        );
      }
      return {
        'entries': [
          for (final e in folder.entries)
            {'name': e.key, 'type': 'file', 'size': e.value},
        ],
      };
    }
    if (r.method == 'POST' && r.path == '/uploads') {
      final data = r.data! as Map;
      final error = createErrors[data['name']];
      if (error != null) throw error;
      final id = 'u${nextId++}';
      sizes[id] = data['size'] as int;
      offsets[id] = 0;
      return {'id': id, 'offset': 0, 'chunkSize': 3};
    }
    final id = r.path.split('/').last;
    if (r.method == 'GET') {
      if (!sizes.containsKey(id)) {
        throw const ApiException(
          code: 'UPLOAD_NOT_FOUND',
          message: 'não existe',
          statusCode: 404,
        );
      }
      return {'offset': offsets[id], 'size': sizes[id], 'chunkSize': 3};
    }
    if (r.method == 'DELETE') return {};
    if (r.method == 'PATCH') {
      if (patchError != null) {
        offsets[id] = offsets[id]! + bytesBeforeFailure;
        bytesBeforeFailure = 0;
        throw patchError!;
      }
      offsets[id] = offsets[id]! + (r.data! as int);
      return {'offset': offsets[id], 'done': offsets[id] == sizes[id]};
    }
    throw StateError('pedido inesperado ${r.method} ${r.path}');
  }
}

void main() {
  late FakeApiClient api;
  late _Server server;
  late MemoryBackupStore store;
  late FakeMediaLibrary library;
  late FakeNetwork network;
  var clock = DateTime(2026, 11, 25, 10);

  final nov = DateTime(2026, 11, 20, 9);
  final mar = DateTime(2026, 3, 2, 18);

  setUp(() {
    api = FakeApiClient();
    server = _Server(api);
    store = MemoryBackupStore()
      ..settings = const BackupSettings(
        enabled: true,
        albumIds: ['cam'],
        serverUrl: 'http://fake',
        owner: 'http://fake#1',
      );
    library = FakeMediaLibrary();
    network = FakeNetwork();
    clock = DateTime(2026, 11, 25, 10);
  });

  BackupRunner runner({Duration? timeLimit}) => BackupRunner(
    api: api,
    store: store,
    library: library,
    network: network,
    uploader: ResumableUploader(api, maxRetries: 0, delay: (_) async {}),
    now: () => clock,
    timeLimit: timeLimit,
  );

  test(
    'copia as fotos novas, das mais recentes para as mais antigas, por AAAA/MM',
    () async {
      library.byAlbum = {
        'cam': [
          memAsset('1', 'IMG_mar.jpg', mar, content: 'março'),
          memAsset('2', 'IMG_nov.jpg', nov, content: 'novembro'),
        ],
        'wa': [memAsset('3', 'nao.jpg', nov)], // álbum não escolhido
      };

      expect(await runner().run(), BackupOutcome.complete);

      expect(server.created, [
        {
          'path': 'Fotos do telemóvel/2026/11',
          'name': 'IMG_nov.jpg',
          'size': 8,
        },
        {
          'path': 'Fotos do telemóvel/2026/03',
          'name': 'IMG_mar.jpg',
          'size': 6,
        },
      ]);
      expect(server.created.first['path'], BackupSettings.folderFor(nov));
      expect(api.requests.first.query, isNull); // /auth/me
      expect(api.requests.where((r) => r.path == '/uploads').first.query, {
        'space': 'personal',
      });
      expect(store.done, {'1', '2'});
      expect(store.pending, isEmpty);
      expect(store.status.phase, BackupPhase.idle);
      expect(store.status.remaining, 0);
      expect(store.status.lastCompleteAt, clock);
      expect(store.locked, isFalse);
      // Durante a execução, o estado mostrou o progresso.
      expect(
        store.statuses.any(
          (s) => s.isRunning && s.currentName == 'IMG_nov.jpg',
        ),
        isTrue,
      );
    },
  );

  test('o que já foi copiado não volta a ser enviado', () async {
    library.byAlbum = {
      'cam': [memAsset('1', 'a.jpg', nov), memAsset('2', 'b.jpg', nov)],
    };
    store
      ..owner = 'http://fake#1'
      ..done.add('1');
    await runner().run();
    expect(server.created.map((d) => d['name']), ['b.jpg']);
  });

  test(
    'já está no servidor com o mesmo nome e tamanho: só marca como copiada',
    () async {
      library.byAlbum = {
        'cam': [
          memAsset('1', 'igual.jpg', nov, content: 'abc'),
          memAsset('2', 'mudou.jpg', nov, content: 'abcdef'),
        ],
      };
      server.files['Fotos do telemóvel/2026/11'] = {
        'igual.jpg': 3,
        'mudou.jpg': 99,
      };
      await runner().run();
      expect(server.created.map((d) => d['name']), ['mudou.jpg']);
      expect(store.done, {'1', '2'});
      // A pasta é listada uma vez, não por foto.
      expect(api.requests.where((r) => r.path == '/files'), hasLength(1));
    },
  );

  group('retomar depois de a app fechar', () {
    test('o id do envio fica guardado antes de os bytes seguirem; '
        'na passagem seguinte continua de onde ficou', () async {
      library.byAlbum = {
        'cam': [memAsset('1', 'video.mp4', nov, content: 'abcdefghi')],
      };
      // A rede cai a meio do primeiro pedaço (já tinham chegado 2 bytes).
      server
        ..patchError = ApiException.network()
        ..bytesBeforeFailure = 2;

      expect(await runner().run(), BackupOutcome.failed);
      expect(store.status.phase, BackupPhase.waitingNetwork);
      expect(store.pending['1']?.uploadId, 'u0');
      expect(store.done, isEmpty);

      // "A app voltou a abrir": a rede voltou.
      server.patchError = null;
      api.requests.clear();
      expect(await runner().run(), BackupOutcome.complete);

      expect(server.created, isEmpty); // não começou outro envio
      expect(server.patches.first.query, {'offset': 2, 'length': 3});
      expect(server.offsets['u0'], 9);
      expect(store.done, {'1'});
      expect(store.pending, isEmpty);
    });

    test(
      'se o servidor já esqueceu o envio (expirou), começa um novo',
      () async {
        library.byAlbum = {
          'cam': [memAsset('1', 'a.jpg', nov, content: 'abc')],
        };
        store
          ..owner = 'http://fake#1'
          ..pending = {'1': const PendingUpload(uploadId: 'velho', size: 3)};
        await runner().run();
        expect(server.created.single['name'], 'a.jpg');
        expect(store.done, {'1'});
      },
    );
  });

  group('rede', () {
    setUp(() {
      library.byAlbum = {
        'cam': [memAsset('1', 'a.jpg', nov)],
      };
    });

    test('só Wi-Fi e está em dados móveis: espera, sem enviar nada', () async {
      network.kind = NetworkKind.mobile;
      expect(await runner().run(), BackupOutcome.skipped);
      expect(store.status.phase, BackupPhase.waitingWifi);
      expect(server.created, isEmpty);
    });

    test('com "usar dados móveis" envia em dados', () async {
      network.kind = NetworkKind.mobile;
      store.settings = store.settings.copyWith(allowMobileData: true);
      expect(await runner().run(), BackupOutcome.complete);
      expect(server.created, hasLength(1));
    });

    test('sem rede nenhuma: à espera de rede', () async {
      network.kind = NetworkKind.none;
      await runner().run();
      expect(store.status.phase, BackupPhase.waitingNetwork);
      expect(server.created, isEmpty);
    });
  });

  test('sem vídeos, se essa for a opção', () async {
    library.byAlbum = {
      'cam': [
        memAsset('1', 'a.jpg', nov),
        memAsset('2', 'b.mp4', nov, isVideo: true),
      ],
    };
    store.settings = store.settings.copyWith(includeVideos: false);
    await runner().run();
    expect(library.lastIncludeVideos, isFalse);
    expect(server.created.map((d) => d['name']), ['a.jpg']);
  });

  group('conta', () {
    setUp(() {
      library.byAlbum = {
        'cam': [memAsset('1', 'a.jpg', nov)],
      };
    });

    test('a app tem outra conta aberta: não envia nada para ela', () async {
      server.userId = 2;
      expect(await runner().run(), BackupOutcome.failed);
      expect(store.status.phase, BackupPhase.sessionExpired);
      expect(server.created, isEmpty);
    });

    test('sessão expirada (401)', () async {
      server.meError = const ApiException(
        code: 'UNAUTHORIZED',
        message: 'x',
        statusCode: 401,
      );
      await runner().run();
      expect(store.status.phase, BackupPhase.sessionExpired);
      expect(store.status.message, contains('Entra outra vez'));
    });

    test(
      'outra conta ligou o backup: o que estava copiado é esquecido',
      () async {
        store
          ..owner = 'http://outro#9'
          ..done.add('1');
        await runner().run();
        expect(server.created, hasLength(1));
        expect(store.owner, 'http://fake#1');
      },
    );
  });

  test('sem acesso às fotos', () async {
    library.currentAccess = MediaAccess.denied;
    await runner().run();
    expect(store.status.phase, BackupPhase.noPermission);
  });

  test('uma foto com problema não impede as outras', () async {
    library.byAlbum = {
      'cam': [
        memAsset('1', 'con.jpg', nov),
        memAsset('2', 'ok.jpg', mar),
        memAsset('3', 'apagada.jpg', DateTime(2026), missing: true),
      ],
    };
    server.createErrors['con.jpg'] = const ApiException(
      code: 'INVALID_NAME',
      message: 'Nome inválido',
      statusCode: 400,
    );
    expect(await runner().run(), BackupOutcome.partial);
    expect(server.created.map((d) => d['name']), ['ok.jpg']);
    expect(store.done, {'2'});
    expect(store.status.remaining, 2);
    expect(store.status.failures, [
      'con.jpg (Nome inválido)',
      'apagada.jpg (já não existe no telemóvel)',
    ]);
  });

  test('sem espaço no servidor: pára e explica', () async {
    library.byAlbum = {
      'cam': [memAsset('1', 'a.jpg', nov), memAsset('2', 'b.jpg', mar)],
    };
    server.createErrors['a.jpg'] = const ApiException(
      code: 'QUOTA_EXCEEDED',
      message: 'Sem espaço',
      statusCode: 413,
    );
    expect(await runner().run(), BackupOutcome.failed);
    expect(store.status.phase, BackupPhase.error);
    expect(store.status.message, 'Sem espaço');
    expect(server.created, isEmpty);
    expect(store.locked, isFalse);
  });

  test('se outro já está a fazer o backup, não começa outro', () async {
    library.byAlbum = {
      'cam': [memAsset('1', 'a.jpg', nov)],
    };
    store.locked = true;
    expect(await runner().run(), BackupOutcome.skipped);
    expect(api.requests, isEmpty);
  });

  test('desligado: não faz nada', () async {
    store.settings = store.settings.copyWith(enabled: false);
    expect(await runner().run(), BackupOutcome.skipped);
    expect(api.requests, isEmpty);
    expect(store.locked, isFalse);
  });

  test(
    'limite de tempo (segundo plano): pára entre fotos e deixa o resto',
    () async {
      library.byAlbum = {
        'cam': [
          memAsset('1', 'a.jpg', nov),
          memAsset('2', 'b.jpg', mar),
          memAsset('3', 'c.jpg', mar),
        ],
      };
      // Cada foto enviada "demora" 5 minutos.
      final normal = server.handle;
      api.responder = (r) {
        if (r.method == 'POST' && r.path == '/uploads') {
          clock = clock.add(const Duration(minutes: 5));
        }
        return normal(r);
      };
      expect(
        await runner(timeLimit: const Duration(minutes: 8)).run(),
        BackupOutcome.partial,
      );
      expect(server.created, hasLength(2));
      expect(store.status.remaining, 1);
      expect(store.status.lastCompleteAt, isNull);
    },
  );
}
