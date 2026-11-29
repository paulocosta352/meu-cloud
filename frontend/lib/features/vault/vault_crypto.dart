import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Senha do cofre errada (a chave protegida não abre).
class WrongVaultPassword implements Exception {
  const WrongVaultPassword();
}

/// O que se guarda no servidor para abrir o cofre (nada disto revela a password nem a chave).
class VaultMetaData {
  const VaultMetaData({
    required this.salt,
    required this.iterations,
    required this.wrappedKey,
  });

  /// Sal do PBKDF2 (aleatório, por cofre).
  final List<int> salt;
  final int iterations;

  /// A chave do cofre, encriptada com a chave que vem da password (AES-GCM).
  final List<int> wrappedKey;

  Map<String, dynamic> toJson() => {
    'v': 1,
    'kdf': 'pbkdf2-sha256',
    'salt': base64Encode(salt),
    'iterations': iterations,
    'wrappedKey': base64Encode(wrappedKey),
  };

  factory VaultMetaData.fromJson(Map<String, dynamic> j) => VaultMetaData(
    salt: base64Decode(j['salt'] as String),
    iterations: (j['iterations'] as num).toInt(),
    wrappedKey: base64Decode(j['wrappedKey'] as String),
  );
}

/// Criptografia do cofre, toda feita NA APP: o servidor nunca vê a password nem a chave.
///
/// - Chave do cofre: 32 bytes aleatórios. Protegida por uma chave derivada da password com
///   PBKDF2-HMAC-SHA256 ([iterations] voltas, para atrasar quem tente adivinhar) e AES-GCM.
/// - Ficheiros: AES-256-GCM aos bocados de [chunkSize] (cada um com o seu nonce aleatório e a
///   sua etiqueta), para um bocado estragado ou trocado ser detetado.
///   Formato atual "MCV2": "MCV2" + tamanho do bocado (4 bytes) + bocados (nonce 12 + dados +
///   etiqueta 16). Cada bocado é autenticado com dados associados (AAD) = índice do bocado
///   (uint32, big-endian) + 1 byte "último bocado" (1 no último, 0 nos outros); assim trocar,
///   repetir ou cortar bocados (mesmo no fim de um bocado) é detetado.
///   O formato antigo "MCV1" (igual, mas sem AAD) só se lê, nunca se escreve.
class VaultCrypto {
  VaultCrypto({this.iterations = 310000, this.chunkSize = 1024 * 1024});

  final int iterations;
  final int chunkSize;

  static final _aes = AesGcm.with256bits();
  static const _magicV1 = [
    0x4d,
    0x43,
    0x56,
    0x31,
  ]; // "MCV1" (sem AAD, só leitura)
  static const _magicV2 = [0x4d, 0x43, 0x56, 0x32]; // "MCV2"
  static const _overhead = 12 + 16; // nonce + etiqueta

  /// Dados associados de um bocado: índice (uint32 big-endian) + 1 byte "último".
  static List<int> _aad(int index, {required bool last}) =>
      (ByteData(5)
            ..setUint32(0, index)
            ..setUint8(4, last ? 1 : 0))
          .buffer
          .asUint8List();
  static final _random = Random.secure();

  static List<int> _randomBytes(int n) => [
    for (var i = 0; i < n; i++) _random.nextInt(256),
  ];

  Future<SecretKey> _passwordKey(
    String password,
    List<int> salt,
    int iterations,
  ) => Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: iterations,
    bits: 256,
  ).deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: salt);

  /// Cofre novo: chave aleatória protegida pela [password]. Devolve o que se guarda no
  /// servidor e a chave (só fica na memória da app).
  Future<(VaultMetaData, SecretKey)> create(String password) async {
    final key = SecretKey(_randomBytes(32));
    final salt = _randomBytes(16);
    final wrapping = await _passwordKey(password, salt, iterations);
    final box = await _aes.encrypt(
      await key.extractBytes(),
      secretKey: wrapping,
      nonce: _randomBytes(12),
    );
    return (
      VaultMetaData(
        salt: salt,
        iterations: iterations,
        wrappedKey: box.concatenation(),
      ),
      key,
    );
  }

  /// Abre o cofre com a [password]. Lança [WrongVaultPassword] se não for a certa.
  Future<SecretKey> unlock(String password, VaultMetaData meta) async {
    final wrapping = await _passwordKey(password, meta.salt, meta.iterations);
    try {
      final box = SecretBox.fromConcatenation(
        meta.wrappedKey,
        nonceLength: 12,
        macLength: 16,
      );
      return SecretKey(await _aes.decrypt(box, secretKey: wrapping));
    } on SecretBoxAuthenticationError {
      throw const WrongVaultPassword();
    }
  }

  /// Encripta [data] com a chave do cofre (formato "MCV2").
  Future<Uint8List> encrypt(List<int> data, SecretKey key) async {
    final out = BytesBuilder(copy: false)
      ..add(_magicV2)
      ..add((ByteData(4)..setUint32(0, chunkSize)).buffer.asUint8List());
    // Um ficheiro vazio tem exatamente um bocado (vazio), que é o último.
    final count = data.isEmpty ? 1 : (data.length + chunkSize - 1) ~/ chunkSize;
    for (var i = 0; i < count; i++) {
      final start = i * chunkSize;
      final end = min(start + chunkSize, data.length);
      final box = await _aes.encrypt(
        data.sublist(start, end),
        secretKey: key,
        nonce: _randomBytes(12),
        aad: _aad(i, last: i == count - 1),
      );
      out.add(box.concatenation());
    }
    return out.toBytes();
  }

  /// Desencripta o que [encrypt] produziu (e ficheiros "MCV1" antigos). Lança
  /// [FormatException] se estiver estragado, com bocados trocados ou cortado.
  Future<Uint8List> decrypt(List<int> data, SecretKey key) async {
    if (data.length < 8) {
      throw const FormatException('Não é um ficheiro do cofre');
    }
    final v2 = _startsWith(data, _magicV2);
    if (!v2 && !_startsWith(data, _magicV1)) {
      throw const FormatException('Não é um ficheiro do cofre');
    }
    // Em "MCV2" tem de haver pelo menos um bocado (cortar tudo também é adulterar).
    if (v2 && data.length == 8) {
      throw const FormatException('Ficheiro do cofre incompleto');
    }
    final size = ByteData.sublistView(Uint8List.fromList(data.sublist(4, 8)))
        .getUint32(0);
    final boxSize = size + _overhead;
    final out = BytesBuilder(copy: false);
    var index = 0;
    for (var start = 8; start < data.length; start += boxSize, index++) {
      final end = min(start + boxSize, data.length);
      if (end - start < _overhead) {
        throw const FormatException('Ficheiro do cofre estragado');
      }
      try {
        final box = SecretBox.fromConcatenation(
          data.sublist(start, end),
          nonceLength: 12,
          macLength: 16,
        );
        out.add(
          await _aes.decrypt(
            box,
            secretKey: key,
            aad: v2 ? _aad(index, last: end >= data.length) : const [],
          ),
        );
      } on SecretBoxAuthenticationError {
        throw const FormatException('Ficheiro do cofre estragado');
      }
    }
    return out.toBytes();
  }

  /// Texto (ex.: a lista dos ficheiros) encriptado com a chave do cofre.
  Future<Uint8List> encryptJson(Object value, SecretKey key) =>
      encrypt(utf8.encode(jsonEncode(value)), key);

  Future<Object?> decryptJson(List<int> data, SecretKey key) async =>
      jsonDecode(utf8.decode(await decrypt(data, key)));

  static bool _startsWith(List<int> data, List<int> magic) {
    for (var i = 0; i < magic.length; i++) {
      if (data[i] != magic[i]) return false;
    }
    return true;
  }

  /// Nome ao acaso para um bloco no servidor (não revela nada do ficheiro).
  static String randomId() =>
      base64UrlEncode(_randomBytes(18)).replaceAll('=', '');
}
