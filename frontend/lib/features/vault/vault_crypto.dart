import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Wrong vault password (the protected key doesn't open).
class WrongVaultPassword implements Exception {
  const WrongVaultPassword();
}

/// What is stored on the server to open the vault (none of it reveals the password or the key).
class VaultMetaData {
  const VaultMetaData({
    required this.salt,
    required this.iterations,
    required this.wrappedKey,
    this.recoverySalt,
    this.recoveryWrappedKey,
  });

  /// PBKDF2 salt (random, per vault).
  final List<int> salt;
  final int iterations;

  /// The vault key, encrypted with the password-derived key (AES-GCM).
  final List<int> wrappedKey;

  /// The SAME vault key, encrypted with the recovery key (for users who forget the
  /// password). `null` = vault without a recovery key (created before it existed).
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

/// Vault cryptography, done entirely IN THE APP: the server never sees the password or the key.
///
/// - Vault key: 32 random bytes. Protected by a key derived from the password with
///   PBKDF2-HMAC-SHA256 ([iterations] rounds, to slow down guessing) and AES-GCM.
/// - Files: AES-256-GCM in [chunkSize] chunks (each with its own random nonce and
///   tag), so a corrupted or swapped chunk is detected.
///   Current "MCV2" format: "MCV2" + chunk size (4 bytes) + chunks (12-byte nonce + data +
///   16-byte tag). Each chunk is authenticated with associated data (AAD) = chunk index
///   (uint32, big-endian) + 1 "last chunk" byte (1 on the last, 0 on the others); so swapping,
///   repeating or truncating chunks (even at a chunk boundary at the end) is detected.
///   The old "MCV1" format (same, but without AAD) is read-only, never written.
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
  ]; // "MCV1" (no AAD, read-only)
  static const _magicV2 = [0x4d, 0x43, 0x56, 0x32]; // "MCV2"
  static const _overhead = 12 + 16; // nonce + tag

  /// Associated data for a chunk: index (uint32 big-endian) + 1 "last" byte.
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

  /// New vault: random key protected by [password]. Returns what is stored on the
  /// server and the key (kept only in app memory).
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

  /// Opens the vault with [password]. Throws [WrongVaultPassword] if it's wrong.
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

  // ------------------------------------------------------------ recovery key

  /// Recovery key letters and digits, excluding look-alikes (0/O, 1/I): 32 symbols.
  static const _recoveryAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  /// 20 random bytes (160 bits) → 32 characters in groups of 4: "K7QM-4XZP-…".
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

  /// The inverse of [formatRecovery]; accepts lowercase, spaces and hyphens. `null` = invalid.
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

  /// The recovery key already has 160 random bits: it doesn't need a slow KDF, just HKDF.
  Future<SecretKey> _recoveryWrapping(List<int> recovery, List<int> salt) =>
      Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
        secretKey: SecretKey(recovery),
        nonce: salt,
        info: utf8.encode('meu-cloud vault recovery'),
      );

  /// Adds (or replaces) the recovery key: protects the SAME [key] with a new key.
  /// Returns the updated meta and the key for the user to keep (only shown now).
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

  /// Opens the vault with the recovery key. Throws [WrongVaultPassword] if it doesn't work.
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

  /// Protects [key] with a new password (new salt). The recovery key keeps working.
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

  /// Encrypted file size (header + nonce and tag per chunk + the data).
  int encryptedLength(int plainLength) {
    final count = plainLength == 0
        ? 1
        : (plainLength + chunkSize - 1) ~/ chunkSize;
    return 8 + count * _overhead + plainLength;
  }

  /// Encrypts chunk by chunk as [input] arrives ("MCV2" format, same as [encrypt]):
  /// only one chunk at a time is held in memory, so the size isn't limited by the
  /// app's memory. [length] must be the exact size (to mark the last chunk).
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
    // The last chunk (in an empty file it's the only one, and empty).
    yield await seal(buffer.takeBytes());
  }

  /// Encrypts [data] with the vault key ("MCV2" format).
  Future<Uint8List> encrypt(List<int> data, SecretKey key) async {
    final out = BytesBuilder(copy: false)
      ..add(_magicV2)
      ..add((ByteData(4)..setUint32(0, chunkSize)).buffer.asUint8List());
    // An empty file has exactly one (empty) chunk, which is the last.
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

  /// Decrypts what [encrypt] produced (and old "MCV1" files). Throws
  /// [FormatException] if corrupted, with swapped chunks or truncated.
  Future<Uint8List> decrypt(List<int> data, SecretKey key) async {
    if (data.length < 8) {
      throw const FormatException('Não é um ficheiro do cofre');
    }
    final v2 = _startsWith(data, _magicV2);
    if (!v2 && !_startsWith(data, _magicV1)) {
      throw const FormatException('Não é um ficheiro do cofre');
    }
    // In "MCV2" there must be at least one chunk (truncating everything is also tampering).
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

  /// Text (e.g. the file list) encrypted with the vault key.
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

  /// Random name for a blob on the server (reveals nothing about the file).
  static String randomId() =>
      base64UrlEncode(_randomBytes(18)).replaceAll('=', '');
}
