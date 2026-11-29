import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/features/vault/vault_crypto.dart';

void main() {
  // Poucas voltas e blocos pequenos para os testes serem rápidos.
  final crypto = VaultCrypto(iterations: 10, chunkSize: 16);

  Uint8List bytesOf(int n) =>
      Uint8List.fromList([for (var i = 0; i < n; i++) (i * 7 + 3) % 256]);

  late SecretKey key;
  setUp(() async {
    final (_, k) = await crypto.create('password-do-cofre');
    key = k;
  });

  group('criar e abrir o cofre', () {
    test('a password certa devolve a mesma chave que foi criada', () async {
      final (meta, created) = await crypto.create('password-do-cofre');
      final unlocked = await crypto.unlock('password-do-cofre', meta);
      expect(await unlocked.extractBytes(), await created.extractBytes());
    });

    test('a chave tem 32 bytes', () async {
      expect(await key.extractBytes(), hasLength(32));
    });

    test('uma password errada lança WrongVaultPassword', () async {
      final (meta, _) = await crypto.create('password-do-cofre');
      expect(
        crypto.unlock('outra-password', meta),
        throwsA(isA<WrongVaultPassword>()),
      );
    });

    test('a password em branco só abre um cofre criado em branco', () async {
      final (meta, _) = await crypto.create('password-do-cofre');
      expect(crypto.unlock('', meta), throwsA(isA<WrongVaultPassword>()));
    });

    test('guarda as voltas e um sal de 16 bytes', () async {
      final (meta, _) = await crypto.create('x' * 8);
      expect(meta.iterations, 10);
      expect(meta.salt, hasLength(16));
    });

    test('cada cofre tem sal e chave diferentes', () async {
      final (a, ka) = await crypto.create('igual-igual');
      final (b, kb) = await crypto.create('igual-igual');
      expect(a.salt, isNot(b.salt));
      expect(a.wrappedKey, isNot(b.wrappedKey));
      expect(await ka.extractBytes(), isNot(await kb.extractBytes()));
    });

    test('a chave guardada não contém a chave em claro', () async {
      final (meta, created) = await crypto.create('password-do-cofre');
      final raw = await created.extractBytes();
      expect(
        String.fromCharCodes(meta.wrappedKey)
            .contains(String.fromCharCodes(raw)),
        isFalse,
      );
    });

    test(
      'toJson e fromJson fazem a ida e volta e ainda abrem o cofre',
      () async {
        final (meta, created) = await crypto.create('password-do-cofre');
        final json =
            jsonDecode(jsonEncode(meta.toJson())) as Map<String, dynamic>;
        expect(json['v'], 1);
        expect(json['kdf'], 'pbkdf2-sha256');
        final back = VaultMetaData.fromJson(json);
        expect(back.iterations, meta.iterations);
        expect(back.salt, meta.salt);
        expect(back.wrappedKey, meta.wrappedKey);
        final unlocked = await crypto.unlock('password-do-cofre', back);
        expect(await unlocked.extractBytes(), await created.extractBytes());
      },
    );

    test(
      'abre com as voltas guardadas no cofre, não as da instância',
      () async {
        final (meta, created) = await crypto.create('password-do-cofre');
        final other = VaultCrypto(iterations: 999, chunkSize: 16);
        final unlocked = await other.unlock('password-do-cofre', meta);
        expect(await unlocked.extractBytes(), await created.extractBytes());
      },
    );

    test('aceita passwords com acentos e símbolos', () async {
      const password = 'pässwörd-ção-€-😀';
      final (meta, _) = await crypto.create(password);
      await crypto.unlock(password, meta);
    });
  });

  group('encriptar e desencriptar ficheiros', () {
    for (final size in [0, 1, 15, 16, 17, 32, 33, 48, 100]) {
      test('ida e volta com $size bytes (bloco de 16)', () async {
        final data = bytesOf(size);
        final encrypted = await crypto.encrypt(data, key);
        expect(await crypto.decrypt(encrypted, key), data);
      });
    }

    test(
      'um ficheiro vazio gera um bloco (cabeçalho + nonce + etiqueta)',
      () async {
        final encrypted = await crypto.encrypt(const [], key);
        expect(encrypted.length, 8 + 12 + 16);
      },
    );

    test('múltiplo exato do bloco não acrescenta um bloco vazio', () async {
      final encrypted = await crypto.encrypt(bytesOf(32), key);
      expect(encrypted.length, 8 + 2 * (12 + 16 + 16));
    });

    test('1 byte a mais do que o bloco gera mais um bloco', () async {
      final encrypted = await crypto.encrypt(bytesOf(17), key);
      expect(encrypted.length, 8 + (12 + 16 + 16) + (12 + 1 + 16));
    });

    test(
      'o ficheiro encriptado começa com MCV2 e o tamanho do bloco',
      () async {
        final encrypted = await crypto.encrypt(bytesOf(5), key);
        expect(encrypted.sublist(0, 4), utf8.encode('MCV2'));
        expect(ByteData.sublistView(encrypted).getUint32(4), 16);
      },
    );

    test('o texto original não aparece no ficheiro encriptado', () async {
      final data = utf8.encode('conteudo muito secreto do cofre');
      final encrypted = await VaultCrypto(chunkSize: 1024).encrypt(data, key);
      expect(
        utf8.decode(encrypted, allowMalformed: true),
        isNot(contains('secreto')),
      );
    });

    test(
      'dois envios do mesmo ficheiro dão resultados diferentes (nonces novos)',
      () async {
        final data = bytesOf(40);
        final a = await crypto.encrypt(data, key);
        final b = await crypto.encrypt(data, key);
        expect(a, isNot(b));
        expect(await crypto.decrypt(a, key), data);
        expect(await crypto.decrypt(b, key), data);
      },
    );

    test('todos os blocos do mesmo ficheiro têm nonces diferentes', () async {
      final encrypted = await crypto.encrypt(bytesOf(16 * 5), key);
      const box = 12 + 16 + 16;
      final nonces = {
        for (var i = 0; i < 5; i++)
          base64Encode(encrypted.sublist(8 + i * box, 8 + i * box + 12)),
      };
      expect(nonces, hasLength(5));
    });

    test(
      'desencripta com o tamanho de bloco gravado, não o da instância',
      () async {
        final data = bytesOf(50);
        final encrypted = await crypto.encrypt(data, key);
        final other = VaultCrypto(iterations: 10, chunkSize: 1000);
        expect(await other.decrypt(encrypted, key), data);
      },
    );

    test(
      'um ficheiro grande com o bloco por defeito (1 MB + 1) faz a ida e volta',
      () async {
        final big = VaultCrypto(iterations: 10);
        final data = bytesOf(1024 * 1024 + 1);
        expect(await big.decrypt(await big.encrypt(data, key), key), data);
      },
    );

    test('outra chave não desencripta (FormatException)', () async {
      final encrypted = await crypto.encrypt(bytesOf(20), key);
      final (_, otherKey) = await crypto.create('outra-password');
      expect(crypto.decrypt(encrypted, otherKey), throwsFormatException);
    });
  });

  group('ficheiros estragados', () {
    late Uint8List good;
    setUp(() async {
      good = await crypto.encrypt(bytesOf(40), key);
    });

    test('um byte alterado nos dados lança FormatException', () async {
      final bad = Uint8List.fromList(good)..[8 + 12 + 2] ^= 0xff;
      expect(crypto.decrypt(bad, key), throwsFormatException);
    });

    test('um byte alterado na etiqueta lança FormatException', () async {
      final bad = Uint8List.fromList(good)..[good.length - 1] ^= 0x01;
      expect(crypto.decrypt(bad, key), throwsFormatException);
    });

    test('um byte alterado no nonce lança FormatException', () async {
      final bad = Uint8List.fromList(good)..[8] ^= 0x01;
      expect(crypto.decrypt(bad, key), throwsFormatException);
    });

    test('cortado a meio de um bloco lança FormatException', () async {
      final cut = good.sublist(0, good.length - 5);
      expect(crypto.decrypt(cut, key), throwsFormatException);
    });

    test('sem o cabeçalho MCV1 lança FormatException', () async {
      final bad = Uint8List.fromList(good)..[0] = 0x58;
      expect(crypto.decrypt(bad, key), throwsFormatException);
    });

    test('dados demasiado curtos lançam FormatException', () async {
      expect(crypto.decrypt(const [], key), throwsFormatException);
      expect(crypto.decrypt(utf8.encode('MCV1'), key), throwsFormatException);
    });

    test('texto qualquer lança FormatException', () async {
      expect(
        crypto.decrypt(utf8.encode('isto não é um ficheiro do cofre'), key),
        throwsFormatException,
      );
    });

    test(
      'um bloco vindo de outro cofre (outra chave) lança FormatException',
      () async {
        final (_, otherKey) = await crypto.create('outra');
        final foreign = await crypto.encrypt(bytesOf(40), otherKey);
        const box = 12 + 16 + 16;
        final mixed = Uint8List.fromList([
          ...good.sublist(0, 8 + box),
          ...foreign.sublist(8 + box, 8 + 2 * box),
        ]);
        expect(crypto.decrypt(mixed, key), throwsFormatException);
      },
    );

    // O índice do bloco entra na autenticação (AAD), por isso trocá-los é detetado.
    test(
      'dois blocos do mesmo ficheiro trocados de sítio lançam FormatException',
      () async {
        const box = 12 + 16 + 16;
        final swapped = Uint8List.fromList([
          ...good.sublist(0, 8),
          ...good.sublist(8 + box, 8 + 2 * box),
          ...good.sublist(8, 8 + box),
          ...good.sublist(8 + 2 * box),
        ]);
        expect(crypto.decrypt(swapped, key), throwsFormatException);
      },
    );

    test(
      'cortado exatamente no fim de um bloco lança FormatException',
      () async {
        const box = 12 + 16 + 16;
        final cut = good.sublist(0, 8 + box);
        expect(crypto.decrypt(cut, key), throwsFormatException);
        expect(crypto.decrypt(good.sublist(0, 8), key), throwsFormatException);
      },
    );

    test('um ficheiro MCV1 antigo (sem AAD) continua a desencriptar', () async {
      final data = bytesOf(40);
      final out = BytesBuilder()
        ..add(utf8.encode('MCV1'))
        ..add((ByteData(4)..setUint32(0, 16)).buffer.asUint8List());
      final aes = AesGcm.with256bits();
      for (var start = 0; start < data.length; start += 16) {
        final box = await aes.encrypt(
          data.sublist(
            start,
            start + 16 > data.length ? data.length : start + 16,
          ),
          secretKey: key,
          nonce: List.filled(12, start + 1),
        );
        out.add(box.concatenation());
      }
      expect(await crypto.decrypt(out.toBytes(), key), data);
    });
  });

  group('JSON encriptado', () {
    test('ida e volta com uma lista de mapas', () async {
      final value = [
        {'id': 'a', 'name': 'férias.pdf', 'size': 12},
        {'id': 'b', 'name': 'x', 'size': 0},
      ];
      final encrypted = await crypto.encryptJson(value, key);
      expect(await crypto.decryptJson(encrypted, key), value);
    });

    test('ida e volta com uma lista vazia', () async {
      final encrypted = await crypto.encryptJson(<Object>[], key);
      expect(await crypto.decryptJson(encrypted, key), isEmpty);
    });

    test('o texto não fica visível', () async {
      final encrypted = await crypto.encryptJson({'name': 'segredo.pdf'}, key);
      expect(
        utf8.decode(encrypted, allowMalformed: true),
        isNot(contains('segredo')),
      );
    });

    test('decryptJson de dados estragados lança FormatException', () async {
      final bad = Uint8List.fromList(await crypto.encryptJson([1], key))
        ..[20] ^= 0xff;
      expect(crypto.decryptJson(bad, key), throwsFormatException);
    });
  });

  group('randomId', () {
    test('só tem caracteres aceites pelo servidor e cabe em 64', () {
      final id = VaultCrypto.randomId();
      expect(RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(id), isTrue);
    });

    test('não repete', () {
      final ids = {for (var i = 0; i < 200; i++) VaultCrypto.randomId()};
      expect(ids, hasLength(200));
    });

    test('nunca é "index" (o nome reservado da lista)', () {
      expect({
        for (var i = 0; i < 100; i++) VaultCrypto.randomId(),
      }, isNot(contains('index')));
    });
  });
}
