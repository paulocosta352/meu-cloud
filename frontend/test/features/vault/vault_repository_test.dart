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
