import 'dart:async';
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

  group('formatRecovery e parseRecovery', () {
    // 20 bytes fixos, para não depender de sorte.
    final bytes20 = [for (var i = 0; i < 20; i++) (i * 37 + 11) % 256];
    final format = RegExp(r'^([A-HJ-NP-Z2-9]{4}-){7}[A-HJ-NP-Z2-9]{4}$');

    test('20 bytes dão 32 caracteres em 8 grupos de 4 separados por hífen', () {
      final text = VaultCrypto.formatRecovery(bytes20);
      expect(text, hasLength(39));
      expect(format.hasMatch(text), isTrue, reason: text);
    });

    test('só usa letras e números que não se confundem (sem 0, O, 1, I)', () {
      for (var seed = 0; seed < 50; seed++) {
        final text = VaultCrypto.formatRecovery([
          for (var i = 0; i < 20; i++) (i * 13 + seed * 29) % 256,
        ]);
        expect(text, isNot(matches(RegExp('[01OI]'))), reason: text);
      }
    });

    test('bytes todos a zero dão só "A" e todos a 255 dão só "9"', () {
      expect(
        VaultCrypto.formatRecovery(List.filled(20, 0)),
        'AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA',
      );
      expect(
        VaultCrypto.formatRecovery(List.filled(20, 255)),
        '9999-9999-9999-9999-9999-9999-9999-9999',
      );
    });

    test('a mesma entrada dá sempre o mesmo texto', () {
      expect(
        VaultCrypto.formatRecovery(bytes20),
        VaultCrypto.formatRecovery(bytes20),
      );
    });

    test('parse é o contrário de format (ida e volta)', () {
      final text = VaultCrypto.formatRecovery(bytes20);
      expect(VaultCrypto.parseRecovery(text), bytes20);
    });

    test('ida e volta com bytes diferentes', () {
      for (var seed = 0; seed < 30; seed++) {
        final data = [for (var i = 0; i < 20; i++) (i * 91 + seed * 17) % 256];
        expect(
          VaultCrypto.parseRecovery(VaultCrypto.formatRecovery(data)),
          data,
        );
      }
    });

    test('aceita minúsculas', () {
      final text = VaultCrypto.formatRecovery(bytes20).toLowerCase();
      expect(VaultCrypto.parseRecovery(text), bytes20);
    });

    test('aceita espaços no lugar dos hífenes e à volta', () {
      final spaced = VaultCrypto.formatRecovery(bytes20).replaceAll('-', ' ');
      expect(VaultCrypto.parseRecovery('  $spaced '), bytes20);
    });

    test('aceita a chave sem hífenes nem espaços', () {
      final text = VaultCrypto.formatRecovery(bytes20).replaceAll('-', '');
      expect(VaultCrypto.parseRecovery(text), bytes20);
    });

    test('aceita quebras de linha e hífenes a mais (copiar e colar)', () {
      final text = VaultCrypto.formatRecovery(bytes20).replaceAll('-', '--\n');
      expect(VaultCrypto.parseRecovery(text), bytes20);
    });

    test('texto vazio ou só com espaços devolve null', () {
      expect(VaultCrypto.parseRecovery(''), isNull);
      expect(VaultCrypto.parseRecovery('   '), isNull);
      expect(VaultCrypto.parseRecovery('----'), isNull);
    });

    test('com menos de 32 caracteres devolve null', () {
      final text = VaultCrypto.formatRecovery(bytes20);
      expect(VaultCrypto.parseRecovery(text.substring(0, 38)), isNull);
      expect(VaultCrypto.parseRecovery('ABCD-EFGH'), isNull);
    });

    test('com mais de 32 caracteres devolve null', () {
      final text = VaultCrypto.formatRecovery(bytes20);
      expect(VaultCrypto.parseRecovery('${text}A'), isNull);
    });

    test('um caractere fora do alfabeto (0, O, 1, I) devolve null', () {
      final text = VaultCrypto.formatRecovery(bytes20).replaceAll('-', '');
      for (final bad in ['0', 'O', '1', 'I']) {
        expect(
          VaultCrypto.parseRecovery(bad + text.substring(1)),
          isNull,
          reason: bad,
        );
      }
    });

    test('um caractere errado (mas válido) dá bytes diferentes', () {
      final text = VaultCrypto.formatRecovery(bytes20);
      final changed = (text[0] == 'A' ? 'B' : 'A') + text.substring(1);
      expect(VaultCrypto.parseRecovery(changed), isNot(bytes20));
    });

    test('símbolos à volta são ignorados e letras acentuadas não contam', () {
      final text = VaultCrypto.formatRecovery(bytes20);
      expect(VaultCrypto.parseRecovery('«$text»!'), bytes20);
      // "ç" é retirado (não é A-Z), por isso falta um caractere.
      expect(VaultCrypto.parseRecovery('ç${text.substring(1)}'), isNull);
    });
  });

  group('chave de recuperação do cofre', () {
    late VaultMetaData base;
    late SecretKey vaultKey;
    setUp(() async {
      final (m, k) = await crypto.create('password-do-cofre');
      base = m;
      vaultKey = k;
    });

    test('um cofre novo não tem chave de recuperação', () {
      expect(base.hasRecovery, isFalse);
      expect(base.recoverySalt, isNull);
      expect(base.recoveryWrappedKey, isNull);
    });

    test(
      'addRecovery devolve o meta com recuperação e a chave em texto',
      () async {
        final (meta, text) = await crypto.addRecovery(base, vaultKey);
        expect(meta.hasRecovery, isTrue);
        expect(meta.recoverySalt, hasLength(16));
        expect(meta.recoveryWrappedKey, isNotEmpty);
        expect(
          RegExp(r'^([A-HJ-NP-Z2-9]{4}-){7}[A-HJ-NP-Z2-9]{4}$').hasMatch(text),
          isTrue,
          reason: text,
        );
      },
    );

    test('addRecovery não mexe na password nem no resto do meta', () async {
      final (meta, _) = await crypto.addRecovery(base, vaultKey);
      expect(meta.salt, base.salt);
      expect(meta.iterations, base.iterations);
      expect(meta.wrappedKey, base.wrappedKey);
      final unlocked = await crypto.unlock('password-do-cofre', meta);
      expect(await unlocked.extractBytes(), await vaultKey.extractBytes());
    });

    test('a chave de recuperação abre o cofre com a mesma chave', () async {
      final (meta, text) = await crypto.addRecovery(base, vaultKey);
      final unlocked = await crypto.unlockWithRecovery(text, meta);
      expect(await unlocked.extractBytes(), await vaultKey.extractBytes());
    });

    test('aceita a chave em minúsculas, com espaços e sem hífenes', () async {
      final (meta, text) = await crypto.addRecovery(base, vaultKey);
      final raw = await vaultKey.extractBytes();
      for (final typed in [
        text.toLowerCase(),
        text.replaceAll('-', ' '),
        ' ${text.replaceAll('-', '')} ',
      ]) {
        final unlocked = await crypto.unlockWithRecovery(typed, meta);
        expect(await unlocked.extractBytes(), raw, reason: typed);
      }
    });

    test('a chave desencripta ficheiros feitos antes da recuperação', () async {
      final data = bytesOf(40);
      final encrypted = await crypto.encrypt(data, vaultKey);
      final (meta, text) = await crypto.addRecovery(base, vaultKey);
      final recovered = await crypto.unlockWithRecovery(text, meta);
      expect(await crypto.decrypt(encrypted, recovered), data);
    });

    test('uma chave de recuperação errada lança WrongVaultPassword', () async {
      final (meta, text) = await crypto.addRecovery(base, vaultKey);
      final other = VaultCrypto.formatRecovery(List.filled(20, 7));
      expect(other, isNot(text));
      await expectLater(
        crypto.unlockWithRecovery(other, meta),
        throwsA(isA<WrongVaultPassword>()),
      );
    });

    test('um caractere trocado na chave lança WrongVaultPassword', () async {
      final (meta, text) = await crypto.addRecovery(base, vaultKey);
      final changed = (text[0] == 'A' ? 'B' : 'A') + text.substring(1);
      await expectLater(
        crypto.unlockWithRecovery(changed, meta),
        throwsA(isA<WrongVaultPassword>()),
      );
    });

    test('texto inválido lança WrongVaultPassword', () async {
      final (meta, _) = await crypto.addRecovery(base, vaultKey);
      for (final bad in ['', 'ABCD-EFGH', 'O' * 32, '1' * 32]) {
        await expectLater(
          crypto.unlockWithRecovery(bad, meta),
          throwsA(isA<WrongVaultPassword>()),
          reason: bad,
        );
      }
    });

    test('um cofre sem recuperação lança WrongVaultPassword', () async {
      final text = VaultCrypto.formatRecovery(List.filled(20, 3));
      await expectLater(
        crypto.unlockWithRecovery(text, base),
        throwsA(isA<WrongVaultPassword>()),
      );
    });

    test('a chave de recuperação de outro cofre não abre este', () async {
      final (_, otherKey) = await crypto.create('outro-cofre');
      final (_, otherText) = await crypto.addRecovery(base, otherKey);
      final (meta, _) = await crypto.addRecovery(base, vaultKey);
      await expectLater(
        crypto.unlockWithRecovery(otherText, meta),
        throwsA(isA<WrongVaultPassword>()),
      );
    });

    test('trocar a chave de recuperação invalida a anterior', () async {
      final (first, oldText) = await crypto.addRecovery(base, vaultKey);
      final (second, newText) = await crypto.addRecovery(first, vaultKey);
      expect(newText, isNot(oldText));
      await expectLater(
        crypto.unlockWithRecovery(oldText, second),
        throwsA(isA<WrongVaultPassword>()),
      );
      final unlocked = await crypto.unlockWithRecovery(newText, second);
      expect(await unlocked.extractBytes(), await vaultKey.extractBytes());
    });

    test('a chave não aparece em claro no meta', () async {
      final (meta, text) = await crypto.addRecovery(base, vaultKey);
      final json = jsonEncode(meta.toJson());
      expect(json, isNot(contains(text)));
      expect(json, isNot(contains(text.replaceAll('-', ''))));
    });

    test('toJson e fromJson guardam e repõem a recuperação', () async {
      final (meta, text) = await crypto.addRecovery(base, vaultKey);
      final json =
          jsonDecode(jsonEncode(meta.toJson())) as Map<String, dynamic>;
      expect(json, containsPair('recoverySalt', isA<String>()));
      expect(json, containsPair('recoveryWrappedKey', isA<String>()));
      final back = VaultMetaData.fromJson(json);
      expect(back.hasRecovery, isTrue);
      expect(back.recoverySalt, meta.recoverySalt);
      expect(back.recoveryWrappedKey, meta.recoveryWrappedKey);
      final unlocked = await crypto.unlockWithRecovery(text, back);
      expect(await unlocked.extractBytes(), await vaultKey.extractBytes());
    });

    test('um meta sem recuperação não escreve os campos no JSON', () {
      final json = base.toJson();
      expect(json.containsKey('recoverySalt'), isFalse);
      expect(json.containsKey('recoveryWrappedKey'), isFalse);
    });

    test(
      'fromJson de um cofre antigo (sem os campos) fica sem recuperação',
      () {
        final back = VaultMetaData.fromJson(base.toJson());
        expect(back.hasRecovery, isFalse);
        expect(back.recoverySalt, isNull);
        expect(back.recoveryWrappedKey, isNull);
      },
    );

    test('copyWith mantém o que não se muda', () async {
      final (meta, _) = await crypto.addRecovery(base, vaultKey);
      final copy = meta.copyWith(iterations: 99);
      expect(copy.iterations, 99);
      expect(copy.salt, meta.salt);
      expect(copy.wrappedKey, meta.wrappedKey);
      expect(copy.recoverySalt, meta.recoverySalt);
      expect(copy.recoveryWrappedKey, meta.recoveryWrappedKey);
    });
  });

  group('changePassword', () {
    late VaultMetaData base;
    late SecretKey vaultKey;
    setUp(() async {
      final (m, k) = await crypto.create('password-antiga');
      base = m;
      vaultKey = k;
    });

    test('a password nova abre o cofre com a mesma chave', () async {
      final meta = await crypto.changePassword(base, vaultKey, 'password-nova');
      final unlocked = await crypto.unlock('password-nova', meta);
      expect(await unlocked.extractBytes(), await vaultKey.extractBytes());
    });

    test('a password antiga deixa de abrir', () async {
      final meta = await crypto.changePassword(base, vaultKey, 'password-nova');
      await expectLater(
        crypto.unlock('password-antiga', meta),
        throwsA(isA<WrongVaultPassword>()),
      );
    });

    test('usa um sal novo e uma chave protegida nova', () async {
      final meta = await crypto.changePassword(base, vaultKey, 'password-nova');
      expect(meta.salt, hasLength(16));
      expect(meta.salt, isNot(base.salt));
      expect(meta.wrappedKey, isNot(base.wrappedKey));
    });

    test('guarda as voltas da instância que muda a password', () async {
      final slower = VaultCrypto(iterations: 25, chunkSize: 16);
      final meta = await slower.changePassword(base, vaultKey, 'password-nova');
      expect(meta.iterations, 25);
      final unlocked = await crypto.unlock('password-nova', meta);
      expect(await unlocked.extractBytes(), await vaultKey.extractBytes());
    });

    test('a chave de recuperação continua a servir', () async {
      final (withRecovery, text) = await crypto.addRecovery(base, vaultKey);
      final meta = await crypto.changePassword(
        withRecovery,
        vaultKey,
        'password-nova',
      );
      expect(meta.recoverySalt, withRecovery.recoverySalt);
      expect(meta.recoveryWrappedKey, withRecovery.recoveryWrappedKey);
      final unlocked = await crypto.unlockWithRecovery(text, meta);
      expect(await unlocked.extractBytes(), await vaultKey.extractBytes());
    });

    test('um cofre sem recuperação continua sem ela', () async {
      final meta = await crypto.changePassword(base, vaultKey, 'password-nova');
      expect(meta.hasRecovery, isFalse);
    });

    test('os ficheiros existentes continuam a abrir', () async {
      final data = bytesOf(50);
      final encrypted = await crypto.encrypt(data, vaultKey);
      final meta = await crypto.changePassword(base, vaultKey, 'password-nova');
      final unlocked = await crypto.unlock('password-nova', meta);
      expect(await crypto.decrypt(encrypted, unlocked), data);
    });
  });

  group('encryptedLength', () {
    test('um ficheiro vazio ocupa cabeçalho + nonce + etiqueta', () {
      expect(crypto.encryptedLength(0), 8 + 28);
    });

    test('1 byte ocupa um bocado', () {
      expect(crypto.encryptedLength(1), 8 + 28 + 1);
    });

    test('exatamente um bocado não acrescenta outro', () {
      expect(crypto.encryptedLength(16), 8 + 28 + 16);
    });

    test('um bocado e 1 byte ocupa dois bocados', () {
      expect(crypto.encryptedLength(17), 8 + 2 * 28 + 17);
    });

    test('vários bocados exatos', () {
      expect(crypto.encryptedLength(48), 8 + 3 * 28 + 48);
    });

    for (final size in [0, 1, 15, 16, 17, 32, 33, 100]) {
      test('coincide com o tamanho real de encrypt ($size bytes)', () async {
        final encrypted = await crypto.encrypt(bytesOf(size), key);
        expect(crypto.encryptedLength(size), encrypted.length);
      });
    }

    test('com o bocado por defeito (1 MB) conta os limites certos', () {
      final big = VaultCrypto(iterations: 10);
      const mb = 1024 * 1024;
      expect(big.encryptedLength(mb), 8 + 28 + mb);
      expect(big.encryptedLength(mb + 1), 8 + 2 * 28 + mb + 1);
    });

    test('4 GB não estoura: 4096 bocados de 1 MB', () {
      final big = VaultCrypto(iterations: 10);
      const gb4 = 4 * 1024 * 1024 * 1024;
      expect(big.encryptedLength(gb4), 8 + 4096 * 28 + gb4);
    });
  });

  group('encryptStream', () {
    /// Junta tudo o que a stream devolve e conta os itens emitidos.
    Future<(Uint8List, int)> collect(Stream<List<int>> s) async {
      final out = BytesBuilder(copy: false);
      var items = 0;
      await for (final p in s) {
        out.add(p);
        items++;
      }
      return (out.takeBytes(), items);
    }

    /// Parte [data] em pedaços de [size] bytes (como um ficheiro lido aos poucos).
    Stream<List<int>> pieces(Uint8List data, int size) async* {
      for (var i = 0; i < data.length; i += size) {
        yield data.sublist(i, i + size > data.length ? data.length : i + size);
      }
    }

    // 0, 1 bocado exato, 1 bocado + 1, vários, vários + resto.
    for (final size in [0, 1, 15, 16, 17, 32, 33, 48, 100]) {
      test('ida e volta com $size bytes (bocado de 16)', () async {
        final data = bytesOf(size);
        final (out, _) = await collect(
          crypto.encryptStream(pieces(data, 5), size, key),
        );
        expect(await crypto.decrypt(out, key), data);
      });

      test('o tamanho de $size bytes bate com encryptedLength', () async {
        final (out, _) = await collect(
          crypto.encryptStream(pieces(bytesOf(size), 5), size, key),
        );
        expect(out.length, crypto.encryptedLength(size));
      });
    }

    test('0 bytes: cabeçalho + um único bocado vazio', () async {
      final (out, count) = await collect(
        crypto.encryptStream(const Stream.empty(), 0, key),
      );
      expect(count, 2);
      expect(out.length, 8 + 28);
      expect(await crypto.decrypt(out, key), isEmpty);
    });

    test('exatamente 1 bocado: não cria um bocado vazio extra', () async {
      final data = bytesOf(16);
      final (out, count) = await collect(
        crypto.encryptStream(Stream.value(data), 16, key),
      );
      expect(count, 2); // cabeçalho + 1 bocado
      expect(await crypto.decrypt(out, key), data);
    });

    test('1 bocado + 1 byte: dois bocados', () async {
      final data = bytesOf(17);
      final (out, count) = await collect(
        crypto.encryptStream(Stream.value(data), 17, key),
      );
      expect(count, 3); // cabeçalho + 2 bocados
      expect(await crypto.decrypt(out, key), data);
    });

    test('vários bocados: um item por bocado, depois do cabeçalho', () async {
      final data = bytesOf(100);
      final (out, count) = await collect(
        crypto.encryptStream(Stream.value(data), 100, key),
      );
      expect(count, 1 + 7); // 100 / 16 = 6,25 -> 7 bocados
      expect(await crypto.decrypt(out, key), data);
    });

    test('começa com MCV2 e o tamanho do bocado', () async {
      final (out, _) = await collect(
        crypto.encryptStream(Stream.value(bytesOf(5)), 5, key),
      );
      expect(out.sublist(0, 4), utf8.encode('MCV2'));
      expect(ByteData.sublistView(out).getUint32(4), 16);
    });

    test('o resultado não depende do tamanho dos pedaços que chegam', () async {
      final data = bytesOf(70);
      for (final size in [1, 3, 16, 17, 70, 1000]) {
        final (out, _) = await collect(
          crypto.encryptStream(pieces(data, size), 70, key),
        );
        expect(
          await crypto.decrypt(out, key),
          data,
          reason: 'pedaços de $size',
        );
      }
    });

    test('ignora pedaços vazios no meio da stream', () async {
      final data = bytesOf(40);
      Stream<List<int>> withEmpty() async* {
        yield const <int>[];
        yield data.sublist(0, 20);
        yield const <int>[];
        yield data.sublist(20);
        yield const <int>[];
      }

      final (out, _) = await collect(
        crypto.encryptStream(withEmpty(), 40, key),
      );
      expect(await crypto.decrypt(out, key), data);
    });

    test('é compatível com o formato de encrypt', () async {
      final data = bytesOf(50);
      final (streamed, _) = await collect(
        crypto.encryptStream(Stream.value(data), 50, key),
      );
      final whole = await crypto.encrypt(data, key);
      expect(streamed.length, whole.length);
      expect(streamed.sublist(0, 8), whole.sublist(0, 8));
      expect(await crypto.decrypt(whole, key), data);
      expect(await crypto.decrypt(streamed, key), data);
    });

    test(
      'dois envios iguais dão resultados diferentes (nonces novos)',
      () async {
        final data = bytesOf(40);
        final (a, _) = await collect(
          crypto.encryptStream(Stream.value(data), 40, key),
        );
        final (b, _) = await collect(
          crypto.encryptStream(Stream.value(data), 40, key),
        );
        expect(a, isNot(b));
      },
    );

    test('o conteúdo original não aparece no resultado', () async {
      final data = utf8.encode('conteudo muito secreto do cofre');
      final (out, _) = await collect(
        crypto.encryptStream(Stream.value(data), data.length, key),
      );
      expect(
        utf8.decode(out, allowMalformed: true),
        isNot(contains('secreto')),
      );
    });

    test('outra chave não desencripta o resultado', () async {
      final (out, _) = await collect(
        crypto.encryptStream(Stream.value(bytesOf(40)), 40, key),
      );
      final (_, otherKey) = await crypto.create('outra-password');
      await expectLater(crypto.decrypt(out, otherKey), throwsFormatException);
    });

    test('com o bocado por defeito (1 MB + 1) faz a ida e volta', () async {
      final big = VaultCrypto(iterations: 10);
      final data = bytesOf(1024 * 1024 + 1);
      final (out, count) = await collect(
        big.encryptStream(pieces(data, 300000), data.length, key),
      );
      expect(count, 3);
      expect(out.length, big.encryptedLength(data.length));
      expect(await big.decrypt(out, key), data);
    });

    test('trocar dois bocados do resultado é detetado', () async {
      final (out, _) = await collect(
        crypto.encryptStream(Stream.value(bytesOf(48)), 48, key),
      );
      const box = 12 + 16 + 16;
      final swapped = Uint8List.fromList([
        ...out.sublist(0, 8),
        ...out.sublist(8 + box, 8 + 2 * box),
        ...out.sublist(8, 8 + box),
        ...out.sublist(8 + 2 * box),
      ]);
      await expectLater(crypto.decrypt(swapped, key), throwsFormatException);
    });

    test('cortar o último bocado do resultado é detetado', () async {
      final (out, _) = await collect(
        crypto.encryptStream(Stream.value(bytesOf(48)), 48, key),
      );
      const box = 12 + 16 + 16;
      await expectLater(
        crypto.decrypt(out.sublist(0, 8 + 2 * box), key),
        throwsFormatException,
      );
    });

    test(
      'se o ficheiro for mais curto do que o anunciado lança StateError',
      () {
        expect(
          collect(crypto.encryptStream(Stream.value(bytesOf(10)), 40, key)),
          throwsStateError,
        );
      },
    );

    test('se o ficheiro crescer durante a leitura lança StateError', () {
      expect(
        collect(crypto.encryptStream(Stream.value(bytesOf(50)), 40, key)),
        throwsStateError,
      );
    });

    test('um ficheiro não vazio anunciado como vazio lança StateError', () {
      expect(
        collect(crypto.encryptStream(Stream.value(bytesOf(1)), 0, key)),
        throwsStateError,
      );
    });

    test('um erro na stream de origem chega a quem lê', () {
      Stream<List<int>> failing() async* {
        yield bytesOf(20);
        throw const FormatException('disco desligado');
      }

      expect(
        collect(crypto.encryptStream(failing(), 40, key)),
        throwsFormatException,
      );
    });

    test(
      'só lê da origem à medida que se consome (não carrega tudo)',
      () async {
        var produced = 0;
        Stream<List<int>> source() async* {
          for (var i = 0; i < 10; i++) {
            produced++;
            yield bytesOf(16);
          }
        }

        final it = StreamIterator(crypto.encryptStream(source(), 160, key));
        expect(await it.moveNext(), isTrue); // cabeçalho
        expect(await it.moveNext(), isTrue); // 1.º bocado
        expect(produced, lessThan(10));
        await it.cancel();
      },
    );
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
