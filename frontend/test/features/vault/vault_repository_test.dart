import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/vault/vault_crypto.dart';
import 'package:meu_cloud/features/vault/vault_repository.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_vault_server.dart';

void main() {
  late FakeApiClient api;
  late FakeVaultServer server;
  late VaultRepository repo;
  final crypto = VaultCrypto(iterations: 10, chunkSize: 16);

  setUp(() {
    api = FakeApiClient();
    server = FakeVaultServer(api);
    repo = VaultRepository(api, crypto: crypto);
  });

  Uint8List bytes(String text) => Uint8List.fromList(utf8.encode(text));

  /// Abre o conteúdo do bloco "index" tal como a app o faria (para ver o que ficou guardado).
  Future<List<dynamic>> storedIndex(SecretKey key) async =>
      await crypto.decryptJson(server.blobs['index']!, key) as List;

  /// Outro "dispositivo": um repositório novo ligado ao mesmo servidor.
  VaultRepository otherDevice() => VaultRepository(api, crypto: crypto);

  group('meta', () {
    test('sem cofre devolve null e pede /vault', () async {
      expect(await repo.meta(), isNull);
      expect(api.requests.single.method, 'GET');
      expect(api.requests.single.path, '/vault');
    });

    test('com cofre devolve os dados da chave', () async {
      await repo.create('password-do-cofre');
      final meta = await otherDevice().meta();
      expect(meta, isNotNull);
      expect(meta!.iterations, 10);
    });

    test('propaga o erro do servidor', () async {
      server.failWith = const ApiException(
        code: 'X',
        message: 'falhou',
        statusCode: 500,
      );
      expect(repo.meta(), throwsA(isA<ApiException>()));
    });
  });

  group('create', () {
    test('grava o meta com PUT /vault e fica aberto e vazio', () async {
      await repo.create('password-do-cofre');
      final put = api.requests.firstWhere(
        (r) => r.method == 'PUT' && r.path == '/vault',
      );
      expect((put.data! as Map).keys, ['meta']);
      expect(server.meta, isNotNull);
      expect(repo.isOpen, isTrue);
      expect(repo.items, isEmpty);
    });

    test('o meta enviado não contém a password', () async {
      await repo.create('password-muito-secreta');
      expect(jsonEncode(server.meta), isNot(contains('secreta')));
    });

    test('grava a lista (index) encriptada, sem texto legível', () async {
      await repo.create('password-do-cofre');
      expect(server.blobs.keys, ['index']);
      expect(
        utf8.decode(server.blobs['index']!, allowMalformed: true),
        isNot(contains('[]')),
      );
    });

    test('o index é enviado como bytes para /vault/blobs/index', () async {
      await repo.create('password-do-cofre');
      final put = api.requests.last;
      expect(put.method, 'PUT');
      expect(put.path, '/vault/blobs/index');
      expect(put.data, isA<Uint8List>());
    });
  });

  group('unlock', () {
    test('com a password certa abre e lê o index', () async {
      await repo.create('password-do-cofre');
      await repo.add('a.txt', bytes('conteudo'));
      final other = otherDevice();
      await other.unlock('password-do-cofre', (await other.meta())!);
      expect(other.isOpen, isTrue);
      expect(other.items.map((i) => i.name), ['a.txt']);
    });

    test('lê /vault/blobs e depois o bloco index', () async {
      await repo.create('password-do-cofre');
      api.requests.clear();
      api.bytesRequests.clear();
      final other = otherDevice();
      final meta = (await other.meta())!;
      await other.unlock('password-do-cofre', meta);
      expect(api.requests.map((r) => r.path), contains('/vault/blobs'));
      expect(api.bytesRequests.single.path, '/vault/blobs/index');
    });

    test(
      'com a password errada lança WrongVaultPassword e fica fechado',
      () async {
        await repo.create('password-do-cofre');
        final other = otherDevice();
        final meta = (await other.meta())!;
        expect(
          other.unlock('errada-errada', meta),
          throwsA(isA<WrongVaultPassword>()),
        );
        await Future<void>.delayed(Duration.zero);
        expect(other.isOpen, isFalse);
      },
    );

    test('sem index no servidor abre com a lista vazia', () async {
      await repo.create('password-do-cofre');
      server.blobs.remove('index');
      final other = otherDevice();
      await other.unlock('password-do-cofre', (await other.meta())!);
      expect(other.isOpen, isTrue);
      expect(other.items, isEmpty);
    });

    test('um index estragado lança FormatException e fica fechado', () async {
      await repo.create('password-do-cofre');
      server.blobs['index'] = Uint8List.fromList(server.blobs['index']!)
        ..[server.blobs['index']!.length - 1] ^= 0xff;
      final other = otherDevice();
      final meta = (await other.meta())!;
      await expectLater(
        other.unlock('password-do-cofre', meta),
        throwsFormatException,
      );
      expect(other.isOpen, isFalse);
    });
  });

  group('add', () {
    late SecretKey key;
    setUp(() async {
      await repo.create('password-do-cofre');
      key = await crypto.unlock(
        'password-do-cofre',
        VaultMetaData.fromJson(server.meta!),
      );
    });

    test('envia o bloco encriptado com um id ao acaso', () async {
      final item = await repo.add('ferias.pdf', bytes('dados do ficheiro'));
      expect(item.name, 'ferias.pdf');
      expect(item.size, 'dados do ficheiro'.length);
      expect(server.blobs.keys, containsAll(['index', item.id]));
      expect(item.id, isNot('ferias.pdf'));
      final stored = server.blobs[item.id]!;
      expect(
        utf8.decode(stored, allowMalformed: true),
        isNot(contains('dados')),
      );
      expect(await crypto.decrypt(stored, key), bytes('dados do ficheiro'));
    });

    test('atualiza o index encriptado com o nome do ficheiro', () async {
      final item = await repo.add('ferias.pdf', bytes('x'));
      final index = await storedIndex(key);
      expect(index, hasLength(1));
      expect((index.single as Map)['id'], item.id);
      expect((index.single as Map)['name'], 'ferias.pdf');
      expect(
        utf8.decode(server.blobs['index']!, allowMalformed: true),
        isNot(contains('ferias')),
      );
    });

    test('guarda o ficheiro antes de atualizar o index', () async {
      api.requests.clear();
      final item = await repo.add('a.txt', bytes('x'));
      final puts = api.requests.where((r) => r.method == 'PUT').toList();
      expect(puts.map((r) => r.path), [
        '/vault/blobs/${item.id}',
        '/vault/blobs/index',
      ]);
    });

    test('vários ficheiros ficam na lista, por ordem', () async {
      await repo.add('a.txt', bytes('1'));
      await repo.add('b.txt', bytes('22'));
      expect(repo.items.map((i) => i.name), ['a.txt', 'b.txt']);
      expect(repo.items.map((i) => i.size), [1, 2]);
      expect(await storedIndex(key), hasLength(2));
    });

    test('um ficheiro vazio também se guarda', () async {
      final item = await repo.add('vazio.txt', Uint8List(0));
      expect(item.size, 0);
      expect(await repo.open(item), isEmpty);
    });

    test('a lista devolvida não se pode alterar por fora', () async {
      await repo.add('a.txt', bytes('1'));
      expect(() => repo.items.clear(), throwsUnsupportedError);
    });

    test('se o envio falhar, o ficheiro não entra na lista', () async {
      server.failWith = const ApiException(
        code: 'FILE_TOO_LARGE',
        message: 'grande',
        statusCode: 413,
      );
      await expectLater(
        repo.add('a.txt', bytes('1')),
        throwsA(isA<ApiException>()),
      );
      expect(repo.items, isEmpty);
    });

    test('com o cofre fechado lança StateError', () async {
      repo.lock();
      expect(() => repo.add('a.txt', bytes('1')), throwsStateError);
    });
  });

  group('open', () {
    test('devolve os bytes originais, pedindo o bloco certo', () async {
      await repo.create('password-do-cofre');
      final item = await repo.add('a.txt', bytes('o meu segredo'));
      api.bytesRequests.clear();
      expect(await repo.open(item), bytes('o meu segredo'));
      expect(api.bytesRequests.single.path, '/vault/blobs/${item.id}');
    });

    test('um bloco alterado no servidor lança FormatException', () async {
      await repo.create('password-do-cofre');
      final item = await repo.add('a.txt', bytes('o meu segredo'));
      server.blobs[item.id] = Uint8List.fromList(server.blobs[item.id]!)
        ..[20] ^= 0x01;
      expect(repo.open(item), throwsFormatException);
    });

    test('um bloco que não existe propaga o erro 404', () async {
      await repo.create('password-do-cofre');
      final item = await repo.add('a.txt', bytes('x'));
      server.blobs.remove(item.id);
      expect(
        repo.open(item),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 404)),
      );
    });

    test('com o cofre fechado lança StateError', () async {
      await repo.create('password-do-cofre');
      final item = await repo.add('a.txt', bytes('x'));
      repo.lock();
      expect(() => repo.open(item), throwsStateError);
    });
  });

  group('remove', () {
    test('apaga o bloco, tira da lista e atualiza o index', () async {
      await repo.create('password-do-cofre');
      final a = await repo.add('a.txt', bytes('1'));
      final b = await repo.add('b.txt', bytes('2'));
      api.requests.clear();
      await repo.remove(a);
      expect(api.requests.first.method, 'DELETE');
      expect(api.requests.first.path, '/vault/blobs/${a.id}');
      expect(server.blobs.keys, isNot(contains(a.id)));
      expect(repo.items.map((i) => i.id), [b.id]);

      final other = otherDevice();
      await other.unlock('password-do-cofre', (await other.meta())!);
      expect(other.items.map((i) => i.name), ['b.txt']);
    });

    test('se o servidor falhar, o ficheiro continua na lista', () async {
      await repo.create('password-do-cofre');
      final a = await repo.add('a.txt', bytes('1'));
      server.failWith = const ApiException(
        code: 'X',
        message: 'falhou',
        statusCode: 500,
      );
      await expectLater(repo.remove(a), throwsA(isA<ApiException>()));
      expect(repo.items, hasLength(1));
    });
  });

  group('lock', () {
    test('limpa a chave e a lista', () async {
      await repo.create('password-do-cofre');
      await repo.add('a.txt', bytes('1'));
      repo.lock();
      expect(repo.isOpen, isFalse);
      expect(repo.items, isEmpty);
    });

    test('depois de fechar volta a abrir com a password', () async {
      await repo.create('password-do-cofre');
      await repo.add('a.txt', bytes('1'));
      repo.lock();
      await repo.unlock('password-do-cofre', (await repo.meta())!);
      expect(repo.items.map((i) => i.name), ['a.txt']);
    });

    test('não faz nenhum pedido ao servidor', () async {
      await repo.create('password-do-cofre');
      api.requests.clear();
      repo.lock();
      expect(api.requests, isEmpty);
    });
  });

  group('destroy', () {
    test('apaga o cofre no servidor (DELETE /vault) e fecha', () async {
      await repo.create('password-do-cofre');
      await repo.add('a.txt', bytes('1'));
      await repo.destroy();
      expect(api.requests.last.method, 'DELETE');
      expect(api.requests.last.path, '/vault');
      expect(server.meta, isNull);
      expect(server.blobs, isEmpty);
      expect(repo.isOpen, isFalse);
      expect(repo.items, isEmpty);
    });

    test('se o servidor falhar, o cofre não fecha', () async {
      await repo.create('password-do-cofre');
      server.failWith = const ApiException(
        code: 'X',
        message: 'falhou',
        statusCode: 500,
      );
      await expectLater(repo.destroy(), throwsA(isA<ApiException>()));
      expect(repo.isOpen, isTrue);
    });
  });

  group('chave de recuperação', () {
    final format = RegExp(r'^([A-HJ-NP-Z2-9]{4}-){7}[A-HJ-NP-Z2-9]{4}$');

    test('create devolve a chave e grava o meta com a recuperação', () async {
      final recovery = await repo.create('password-do-cofre');
      expect(format.hasMatch(recovery), isTrue, reason: recovery);
      final stored = VaultMetaData.fromJson(server.meta!);
      expect(stored.hasRecovery, isTrue);
      expect(repo.hasRecovery, isTrue);
    });

    test('create não envia a chave de recuperação para o servidor', () async {
      final recovery = await repo.create('password-do-cofre');
      expect(jsonEncode(server.meta), isNot(contains(recovery)));
      expect(
        jsonEncode(server.meta),
        isNot(contains(recovery.replaceAll('-', ''))),
      );
    });

    test('create dá uma chave diferente de cada vez', () async {
      final a = await repo.create('password-do-cofre');
      final b = await repo.create('password-do-cofre');
      expect(a, isNot(b));
    });

    test('hasRecovery é falso com o cofre fechado e depois de lock', () async {
      expect(repo.hasRecovery, isFalse);
      await repo.create('password-do-cofre');
      repo.lock();
      expect(repo.hasRecovery, isFalse);
    });

    test('hasRecovery é falso num cofre antigo, sem recuperação', () async {
      final (meta, _) = await crypto.create('password-do-cofre');
      server.meta = meta.toJson();
      await repo.unlock('password-do-cofre', (await repo.meta())!);
      expect(repo.hasRecovery, isFalse);
    });

    test('meta lê a recuperação guardada no servidor', () async {
      await repo.create('password-do-cofre');
      expect((await otherDevice().meta())!.hasRecovery, isTrue);
    });

    group('newRecoveryKey', () {
      test('grava o meta novo com PUT /vault e devolve a nova chave', () async {
        final first = await repo.create('password-do-cofre');
        api.requests.clear();
        final second = await repo.newRecoveryKey();
        expect(format.hasMatch(second), isTrue);
        expect(second, isNot(first));
        final put = api.requests.single;
        expect(put.method, 'PUT');
        expect(put.path, '/vault');
        expect((put.data! as Map).keys, ['meta']);
      });

      test('a chave nova abre o cofre e a anterior deixa de servir', () async {
        final first = await repo.create('password-do-cofre');
        await repo.add('a.txt', bytes('segredo'));
        final second = await repo.newRecoveryKey();
        final meta = (await otherDevice().meta())!;
        await expectLater(
          crypto.unlockWithRecovery(first, meta),
          throwsA(isA<WrongVaultPassword>()),
        );
        final recovered = await crypto.unlockWithRecovery(second, meta);
        final item = repo.items.single;
        expect(
          await crypto.decrypt(server.blobs[item.id]!, recovered),
          bytes('segredo'),
        );
      });

      test('a password continua a abrir o cofre', () async {
        await repo.create('password-do-cofre');
        await repo.newRecoveryKey();
        final other = otherDevice();
        await other.unlock('password-do-cofre', (await other.meta())!);
        expect(other.isOpen, isTrue);
      });

      test('põe a recuperação num cofre antigo que não a tinha', () async {
        final (meta, _) = await crypto.create('password-do-cofre');
        server.meta = meta.toJson();
        await repo.unlock('password-do-cofre', (await repo.meta())!);
        expect(repo.hasRecovery, isFalse);
        final recovery = await repo.newRecoveryKey();
        expect(repo.hasRecovery, isTrue);
        expect(VaultMetaData.fromJson(server.meta!).hasRecovery, isTrue);
        expect(format.hasMatch(recovery), isTrue);
      });

      test('com o cofre fechado falha sem fazer pedidos', () async {
        await repo.create('password-do-cofre');
        repo.lock();
        api.requests.clear();
        await expectLater(repo.newRecoveryKey(), throwsA(anything));
        expect(api.requests, isEmpty);
      });

      test(
        'se o servidor falhar, a chave anterior continua a servir',
        () async {
          final first = await repo.create('password-do-cofre');
          server.failWith = const ApiException(
            code: 'X',
            message: 'falhou',
            statusCode: 500,
          );
          await expectLater(
            repo.newRecoveryKey(),
            throwsA(isA<ApiException>()),
          );
          server.failWith = null;
          final meta = (await otherDevice().meta())!;
          final key = await crypto.unlockWithRecovery(first, meta);
          expect(await key.extractBytes(), hasLength(32));
        },
      );
    });

    group('changePassword', () {
      test('grava o meta novo e a password nova abre o cofre', () async {
        await repo.create('password-antiga');
        await repo.add('a.txt', bytes('x'));
        api.requests.clear();
        await repo.changePassword('password-nova-1');
        expect(api.requests.single.method, 'PUT');
        expect(api.requests.single.path, '/vault');

        final other = otherDevice();
        final meta = (await other.meta())!;
        await expectLater(
          other.unlock('password-antiga', meta),
          throwsA(isA<WrongVaultPassword>()),
        );
        await other.unlock('password-nova-1', meta);
        expect(other.items.map((i) => i.name), ['a.txt']);
      });

      test('não reenvia os ficheiros nem a lista', () async {
        await repo.create('password-antiga');
        await repo.add('a.txt', bytes('x'));
        final before = {
          for (final e in server.blobs.entries) e.key: List<int>.of(e.value),
        };
        api.requests.clear();
        await repo.changePassword('password-nova-1');
        expect(
          api.requests.where((r) => r.path.startsWith('/vault/blobs')),
          isEmpty,
        );
        expect(server.blobs.keys, before.keys);
        for (final e in server.blobs.entries) {
          expect(e.value, before[e.key]);
        }
      });

      test('a chave de recuperação anterior continua a servir', () async {
        final recovery = await repo.create('password-antiga');
        await repo.changePassword('password-nova-1');
        final meta = (await otherDevice().meta())!;
        final key = await crypto.unlockWithRecovery(recovery, meta);
        expect(await key.extractBytes(), hasLength(32));
      });

      test('o cofre continua aberto e usável', () async {
        await repo.create('password-antiga');
        await repo.changePassword('password-nova-1');
        expect(repo.isOpen, isTrue);
        expect(repo.hasRecovery, isTrue);
        await repo.add('b.txt', bytes('y'));
        expect(repo.items.map((i) => i.name), ['b.txt']);
      });

      test('a password nova não vai para o servidor', () async {
        await repo.create('password-antiga');
        await repo.changePassword('password-super-secreta');
        expect(jsonEncode(server.meta), isNot(contains('secreta')));
      });

      test('com o cofre fechado falha sem fazer pedidos', () async {
        await repo.create('password-antiga');
        repo.lock();
        api.requests.clear();
        await expectLater(
          repo.changePassword('password-nova-1'),
          throwsA(anything),
        );
        expect(api.requests, isEmpty);
      });

      test(
        'se o servidor falhar, a password antiga continua a valer',
        () async {
          await repo.create('password-antiga');
          server.failWith = const ApiException(
            code: 'X',
            message: 'falhou',
            statusCode: 500,
          );
          await expectLater(
            repo.changePassword('password-nova-1'),
            throwsA(isA<ApiException>()),
          );
          server.failWith = null;
          final other = otherDevice();
          await other.unlock('password-antiga', (await other.meta())!);
          expect(other.isOpen, isTrue);
        },
      );
    });

    group('recover', () {
      late String recovery;
      setUp(() async {
        recovery = await repo.create('password-esquecida');
        await repo.add('a.txt', bytes('conteudo'));
        repo.lock();
      });

      test('abre o cofre com a chave e define a password nova', () async {
        final other = otherDevice();
        await other.recover(recovery, 'password-nova-1', (await other.meta())!);
        expect(other.isOpen, isTrue);
        expect(other.items.map((i) => i.name), ['a.txt']);
        expect(other.hasRecovery, isTrue);
        expect(await other.open(other.items.single), bytes('conteudo'));
      });

      test('grava o meta novo: a password nova abre e a antiga não', () async {
        final other = otherDevice();
        await other.recover(recovery, 'password-nova-1', (await other.meta())!);
        final meta = (await otherDevice().meta())!;
        await expectLater(
          crypto.unlock('password-esquecida', meta),
          throwsA(isA<WrongVaultPassword>()),
        );
        final fresh = otherDevice();
        await fresh.unlock('password-nova-1', meta);
        expect(fresh.isOpen, isTrue);
      });

      test('aceita a chave em minúsculas e com espaços', () async {
        final other = otherDevice();
        await other.recover(
          recovery.toLowerCase().replaceAll('-', ' '),
          'password-nova-1',
          (await other.meta())!,
        );
        expect(other.isOpen, isTrue);
      });

      test('a mesma chave de recuperação continua a servir depois', () async {
        final other = otherDevice();
        await other.recover(recovery, 'password-nova-1', (await other.meta())!);
        final again = otherDevice();
        await again.recover(recovery, 'password-nova-2', (await again.meta())!);
        expect(again.isOpen, isTrue);
      });

      test('chave errada lança WrongVaultPassword e não grava nada', () async {
        final other = otherDevice();
        final meta = (await other.meta())!;
        final before = jsonEncode(server.meta);
        api.requests.clear();
        await expectLater(
          other.recover(
            VaultCrypto.formatRecovery(List.filled(20, 9)),
            'password-nova-1',
            meta,
          ),
          throwsA(isA<WrongVaultPassword>()),
        );
        expect(other.isOpen, isFalse);
        expect(jsonEncode(server.meta), before);
        expect(api.requests, isEmpty);
      });

      test('texto que não é uma chave lança WrongVaultPassword', () async {
        final other = otherDevice();
        final meta = (await other.meta())!;
        await expectLater(
          other.recover('isto não é uma chave', 'password-nova-1', meta),
          throwsA(isA<WrongVaultPassword>()),
        );
        expect(other.isOpen, isFalse);
      });

      test('num cofre sem recuperação lança WrongVaultPassword', () async {
        final (meta, _) = await crypto.create('password-esquecida');
        server.meta = meta.toJson();
        final other = otherDevice();
        final stored = (await other.meta())!;
        await expectLater(
          other.recover(recovery, 'password-nova-1', stored),
          throwsA(isA<WrongVaultPassword>()),
        );
        expect(other.isOpen, isFalse);
      });

      test('se o servidor falhar a gravar, o cofre não abre', () async {
        final other = otherDevice();
        final meta = (await other.meta())!;
        server.failWith = const ApiException(
          code: 'X',
          message: 'falhou',
          statusCode: 500,
        );
        await expectLater(
          other.recover(recovery, 'password-nova-1', meta),
          throwsA(isA<ApiException>()),
        );
        expect(other.isOpen, isFalse);
      });
    });
  });

  group('addStream', () {
    late SecretKey key;
    setUp(() async {
      await repo.create('password-do-cofre');
      key = await crypto.unlock(
        'password-do-cofre',
        VaultMetaData.fromJson(server.meta!),
      );
    });

    Stream<List<int>> pieces(Uint8List data, int size) async* {
      for (var i = 0; i < data.length; i += size) {
        yield data.sublist(i, i + size > data.length ? data.length : i + size);
      }
    }

    Uint8List sample(int n) =>
        Uint8List.fromList([for (var i = 0; i < n; i++) (i * 5 + 1) % 256]);

    test('envia o bloco com PUT por stream e a lista a seguir', () async {
      api.requests.clear();
      final data = sample(40);
      final item = await repo.addStream('video.mp4', pieces(data, 7), 40);
      final puts = api.requests.where((r) => r.method == 'PUT').toList();
      expect(puts.map((r) => r.path), [
        '/vault/blobs/${item.id}',
        '/vault/blobs/index',
      ]);
    });

    test('o bloco guardado desencripta igual ao original', () async {
      final data = sample(40);
      final item = await repo.addStream('video.mp4', pieces(data, 7), 40);
      expect(await crypto.decrypt(server.blobs[item.id]!, key), data);
      expect(await repo.open(item), data);
    });

    test('o tamanho enviado bate com encryptedLength', () async {
      final item = await repo.addStream('a.bin', pieces(sample(33), 10), 33);
      expect(server.blobs[item.id]!.length, crypto.encryptedLength(33));
    });

    test('entra na lista com nome, tamanho e id ao acaso', () async {
      final item = await repo.addStream('a.bin', pieces(sample(33), 10), 33);
      expect(item.name, 'a.bin');
      expect(item.size, 33);
      expect(item.id, isNot('a.bin'));
      expect(repo.items.map((i) => i.id), [item.id]);
      final index = await crypto.decryptJson(server.blobs['index']!, key);
      expect((index! as List).single, containsPair('name', 'a.bin'));
    });

    test('o conteúdo não aparece em claro no servidor', () async {
      final data = Uint8List.fromList(utf8.encode('muito secreto ' * 5));
      final item = await repo.addStream('t.txt', pieces(data, 9), data.length);
      expect(
        utf8.decode(server.blobs[item.id]!, allowMalformed: true),
        isNot(contains('secreto')),
      );
    });

    test('um ficheiro vazio também se guarda', () async {
      final item = await repo.addStream('vazio', const Stream.empty(), 0);
      expect(item.size, 0);
      expect(await repo.open(item), isEmpty);
    });

    test('exatamente um bocado, um bocado + 1 e dois bocados', () async {
      for (final size in [16, 17, 32]) {
        final data = sample(size);
        final item = await repo.addStream('f$size', pieces(data, 16), size);
        expect(await repo.open(item), data, reason: '$size bytes');
      }
    });

    test('mistura com add: ambos ficam na lista, por ordem', () async {
      await repo.add('a.txt', bytes('1'));
      await repo.addStream('b.bin', pieces(sample(20), 8), 20);
      expect(repo.items.map((i) => i.name), ['a.txt', 'b.bin']);
      final other = otherDevice();
      await other.unlock('password-do-cofre', (await other.meta())!);
      expect(other.items.map((i) => i.name), ['a.txt', 'b.bin']);
    });

    test('se o servidor recusar, o ficheiro não entra na lista', () async {
      server.failWith = const ApiException(
        code: 'FILE_TOO_LARGE',
        message: 'grande',
        statusCode: 413,
      );
      await expectLater(
        repo.addStream('a.bin', pieces(sample(20), 8), 20),
        throwsA(isA<ApiException>()),
      );
      expect(repo.items, isEmpty);
    });

    test('se o ficheiro for mais curto do que o anunciado, falha', () async {
      await expectLater(
        repo.addStream('a.bin', pieces(sample(10), 8), 20),
        throwsStateError,
      );
      expect(repo.items, isEmpty);
      expect(server.blobs.keys, ['index']);
    });

    test('com o cofre fechado lança StateError', () async {
      repo.lock();
      expect(
        () => repo.addStream('a.bin', pieces(sample(5), 5), 5),
        throwsStateError,
      );
    });
  });

  group('VaultItem', () {
    test('toJson e fromJson fazem a ida e volta', () {
      final item = VaultItem(
        id: 'abc',
        name: 'nome.pdf',
        size: 42,
        addedAt: DateTime.utc(2025, 3, 4, 5, 6, 7),
      );
      final back = VaultItem.fromJson(item.toJson());
      expect(back.id, 'abc');
      expect(back.name, 'nome.pdf');
      expect(back.size, 42);
      expect(back.addedAt, DateTime.utc(2025, 3, 4, 5, 6, 7));
    });
  });
}
