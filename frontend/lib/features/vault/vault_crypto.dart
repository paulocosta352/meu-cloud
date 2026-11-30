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
    this.recoverySalt,
    this.recoveryWrappedKey,
  });

  /// Sal do PBKDF2 (aleatório, por cofre).
  final List<int> salt;
  final int iterations;

  /// A chave do cofre, encriptada com a chave que vem da password (AES-GCM).
  final List<int> wrappedKey;

  /// A MESMA chave do cofre, encriptada com a chave de recuperação (para quem esquece a
  /// password). `null` = cofre sem chave de recuperação (criado antes de ela existir).
  final List<int>? recoverySalt;
  final List<int>? recoveryWrappedKey;

  bool get hasRecovery => recoveryWrappedKey != null;

  VaultMetaData copyWith({
    List<int>? salt,
    int? iterations,
    List<int>? wrappedKey,
    List<int>? recoverySalt,
    List<int>? recoveryWrappedKey,
  }) => VaultMetaData(
    salt: salt ?? this.salt,
    iterations: iterations ?? this.iterations,
    wrappedKey: wrappedKey ?? this.wrappedKey,
    recoverySalt: recoverySalt ?? this.recoverySalt,
    recoveryWrappedKey: recoveryWrappedKey ?? this.recoveryWrappedKey,
  );

  Map<String, dynamic> toJson() => {
    'v': 1,
    'kdf': 'pbkdf2-sha256',
    'salt': base64Encode(salt),
    'iterations': iterations,
    'wrappedKey': base64Encode(wrappedKey),
    if (recoverySalt != null) 'recoverySalt': base64Encode(recoverySalt!),
    if (recoveryWrappedKey != null)
      'recoveryWrappedKey': base64Encode(recoveryWrappedKey!),
  };

  factory VaultMetaData.fromJson(Map<String, dynamic> j) => VaultMetaData(
    salt: base64Decode(j['salt'] as String),
    iterations: (j['iterations'] as num).toInt(),
    wrappedKey: base64Decode(j['wrappedKey'] as String),
    recoverySalt: j['recoverySalt'] == null
        ? null
        : base64Decode(j['recoverySalt'] as String),
    recoveryWrappedKey: j['recoveryWrappedKey'] == null
        ? null
        : base64Decode(j['recoveryWrappedKey'] as String),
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

  // ------------------------------------------------------------ chave de recuperação

  /// Letras e números da chave de recuperação, sem os que se confundem (0/O, 1/I): 32 símbolos.
  static const _recoveryAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  /// 20 bytes aleatórios (160 bits) → 32 caracteres em grupos de 4: "K7QM-4XZP-…".
  static String formatRecovery(List<int> bytes) {
    final out = StringBuffer();
    var buffer = 0;
    var bits = 0;
    var count = 0;
    for (final b in bytes) {
      buffer = ((buffer << 8) | b) & 0xffff;
      bits += 8;
      while (bits >= 5) {
        bits -= 5;
        if (count > 0 && count % 4 == 0) out.write('-');
        out.write(_recoveryAlphabet[(buffer >> bits) & 31]);
        count++;
      }
    }
    return out.toString();
  }

  /// O contrário de [formatRecovery]; aceita minúsculas, espaços e hífenes. `null` = inválida.
  static List<int>? parseRecovery(String text) {
    final clean = text.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (clean.length != 32) return null;
    final out = <int>[];
    var buffer = 0;
    var bits = 0;
    for (final ch in clean.split('')) {
      final v = _recoveryAlphabet.indexOf(ch);
      if (v < 0) return null;
      buffer = ((buffer << 5) | v) & 0xffff;
      bits += 5;
      if (bits >= 8) {
        bits -= 8;
        out.add((buffer >> bits) & 0xff);
      }
    }
    return out;
  }

  /// A chave de recuperação já tem 160 bits aleatórios: não precisa de um KDF lento, só HKDF.
  Future<SecretKey> _recoveryWrapping(List<int> recovery, List<int> salt) =>
      Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
        secretKey: SecretKey(recovery),
        nonce: salt,
        info: utf8.encode('meu-cloud vault recovery'),
      );

  /// Junta (ou troca) a chave de recuperação: protege a MESMA [key] com uma chave nova.
  /// Devolve o meta atualizado e a chave para o utilizador guardar (só aparece agora).
  Future<(VaultMetaData, String)> addRecovery(
    VaultMetaData meta,
    SecretKey key,
  ) async {
    final recovery = _randomBytes(20);
    final salt = _randomBytes(16);
    final box = await _aes.encrypt(
      await key.extractBytes(),
      secretKey: await _recoveryWrapping(recovery, salt),
      nonce: _randomBytes(12),
    );
    return (
      meta.copyWith(
        recoverySalt: salt,
        recoveryWrappedKey: box.concatenation(),
      ),
      formatRecovery(recovery),
    );
  }

  /// Abre o cofre com a chave de recuperação. Lança [WrongVaultPassword] se não servir.
  Future<SecretKey> unlockWithRecovery(String text, VaultMetaData meta) async {
    final recovery = parseRecovery(text);
    final salt = meta.recoverySalt;
    final wrapped = meta.recoveryWrappedKey;
    if (recovery == null || salt == null || wrapped == null) {
      throw const WrongVaultPassword();
    }
    try {
      final box = SecretBox.fromConcatenation(
        wrapped,
        nonceLength: 12,
        macLength: 16,
      );
      return SecretKey(
        await _aes.decrypt(
          box,
          secretKey: await _recoveryWrapping(recovery, salt),
        ),
      );
    } on SecretBoxAuthenticationError {
      throw const WrongVaultPassword();
    }
  }

  /// Protege a [key] com uma password nova (sal novo). A chave de recuperação continua a servir.
  Future<VaultMetaData> changePassword(
    VaultMetaData meta,
    SecretKey key,
    String newPassword,
  ) async {
    final salt = _randomBytes(16);
    final box = await _aes.encrypt(
      await key.extractBytes(),
      secretKey: await _passwordKey(newPassword, salt, iterations),
      nonce: _randomBytes(12),
    );
    return meta.copyWith(
      salt: salt,
      iterations: iterations,
      wrappedKey: box.concatenation(),
    );
  }

  /// Tamanho do ficheiro encriptado (cabeçalho + nonce e etiqueta por bocado + os dados).
  int encryptedLength(int plainLength) {
    final count = plainLength == 0
        ? 1
        : (plainLength + chunkSize - 1) ~/ chunkSize;
    return 8 + count * _overhead + plainLength;
  }

  /// Encripta aos bocados à medida que [input] chega (formato "MCV2", igual a [encrypt]):
  /// só um bocado de cada vez fica em memória, por isso o tamanho não está limitado pela
  /// memória da app. [length] tem de ser o tamanho exato (para marcar o último bocado).
  Stream<List<int>> encryptStream(
    Stream<List<int>> input,
    int length,
    SecretKey key,
  ) async* {
    yield [
      ..._magicV2,
      ...(ByteData(4)..setUint32(0, chunkSize)).buffer.asUint8List(),
    ];
    final count = length == 0 ? 1 : (length + chunkSize - 1) ~/ chunkSize;
    var index = 0;
    var seen = 0;
    final buffer = BytesBuilder(copy: false);
    Future<List<int>> seal(List<int> plain) async => (await _aes.encrypt(
      plain,
      secretKey: key,
      nonce: _randomBytes(12),
      aad: _aad(index, last: index == count - 1),
    )).concatenation();
    await for (final piece in input) {
      seen += piece.length;
      if (seen > length) {
        throw StateError('o ficheiro cresceu enquanto era lido');
      }
      buffer.add(piece);
      while (buffer.length >= chunkSize && index < count - 1) {
        final all = buffer.takeBytes();
        yield await seal(all.sublist(0, chunkSize));
        index++;
        buffer.add(all.sublist(chunkSize));
      }
    }
    if (seen != length) throw StateError('o ficheiro mudou enquanto era lido');
    // O último bocado (num ficheiro vazio é o único, vazio).
    yield await seal(buffer.takeBytes());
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
