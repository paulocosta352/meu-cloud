import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../../core/api/api_client.dart';
import 'vault_crypto.dart';

/// A file in the vault (as stored in the encrypted list).
class VaultItem {
  const VaultItem({
    required this.id,
    required this.name,
    required this.size,
    required this.addedAt,
  });

  /// Blob name on the server (random).
  final String id;
  final String name;
  final int size;
  final DateTime addedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'size': size,
    'addedAt': addedAt.toIso8601String(),
  };

  factory VaultItem.fromJson(Map<String, dynamic> j) => VaultItem(
    id: j['id'] as String,
    name: j['name'] as String,
    size: (j['size'] as num).toInt(),
    addedAt: DateTime.parse(j['addedAt'] as String),
  );
}

/// The vault: everything is encrypted here before going to the server ([VaultCrypto]).
///
/// The server stores: the key data (`/vault`), the encrypted file list (blob
/// "index") and one encrypted blob per file, with a random name.
class VaultRepository {
  VaultRepository(this._api, {VaultCrypto? crypto})
    : crypto = crypto ?? VaultCrypto();

  final ApiClient _api;
  final VaultCrypto crypto;

  static const _indexBlob = 'index';

  /// Key of the open vault (memory only; `null` = locked).
  SecretKey? _key;
  List<VaultItem> _items = const [];

  bool get isOpen => _key != null;
  List<VaultItem> get items => List.unmodifiable(_items);

  /// The vault data on the server (`null` = not created yet).
  Future<VaultMetaData?> meta() async {
    final data = await _api.get('/vault');
    final vault = data['vault'] as Map<String, dynamic>?;
    if (vault == null) return null;
    return VaultMetaData.fromJson(vault['meta'] as Map<String, dynamic>);
  }

  /// The open vault's data (to change the password or recovery key).
  VaultMetaData? _meta;

  /// The open vault has a recovery key.
  bool get hasRecovery => _meta?.hasRecovery ?? false;

  /// Creates the vault with [password] (and leaves it open, empty). Returns the recovery key
  /// for the user to keep: only shown now.
  Future<String> create(String password) async {
    final (base, key) = await crypto.create(password);
    final (meta, recovery) = await crypto.addRecovery(base, key);
    await _api.put('/vault', data: {'meta': meta.toJson()});
    _key = key;
    _meta = meta;
    _items = [];
    await _saveIndex();
    return recovery;
  }

  /// Creates (or replaces) the open vault's recovery key. The previous one stops working.
  Future<String> newRecoveryKey() async {
    final (meta, recovery) = await crypto.addRecovery(_meta!, _openKey);
    await _api.put('/vault', data: {'meta': meta.toJson()});
    _meta = meta;
    return recovery;
  }

  /// Changes the open vault's password (files don't change: only the key's protection).
  Future<void> changePassword(String newPassword) async {
    final meta = await crypto.changePassword(_meta!, _openKey, newPassword);
    await _api.put('/vault', data: {'meta': meta.toJson()});
    _meta = meta;
  }

  /// Forgot password: opens with the recovery key and sets a new password.
  /// Throws [WrongVaultPassword] if the recovery key doesn't work.
  Future<void> recover(
    String recoveryKey,
    String newPassword,
    VaultMetaData meta,
  ) async {
    final key = await crypto.unlockWithRecovery(recoveryKey, meta);
    final updated = await crypto.changePassword(meta, key, newPassword);
    await _api.put('/vault', data: {'meta': updated.toJson()});
    await _open(key, updated);
  }

  /// Opens the vault. Throws [WrongVaultPassword] if the password is wrong.
  Future<void> unlock(String password, VaultMetaData meta) async {
    await _open(await crypto.unlock(password, meta), meta);
  }

  Future<void> _open(SecretKey key, VaultMetaData meta) async {
    final blobs = await _api.get('/vault/blobs');
    final hasIndex = (blobs['blobs'] as List).any(
      (b) => (b as Map)['id'] == _indexBlob,
    );
    var items = <VaultItem>[];
    if (hasIndex) {
      final raw = await _api.getBytes('/vault/blobs/$_indexBlob');
      final list = await crypto.decryptJson(raw, key) as List;
      items = [
        for (final i in list) VaultItem.fromJson(i as Map<String, dynamic>),
      ];
    }
    _key = key;
    _meta = meta;
    _items = items;
  }

  /// Locks the vault: the key is cleared from memory.
  void lock() {
    _key = null;
    _meta = null;
    _items = const [];
  }

  SecretKey get _openKey {
    final key = _key;
    if (key == null) throw StateError('O cofre está fechado');
    return key;
  }

  Future<void> _saveIndex() async {
    final data = await crypto.encryptJson([
      for (final i in _items) i.toJson(),
    ], _openKey);
    await _api.putBytes('/vault/blobs/$_indexBlob', data);
  }

  /// Encrypts and stores a file.
  /// Adds a file read in chunks ([data], with [length] bytes): it is encrypted and
  /// uploaded as it's read, without the whole file in memory.
  Future<VaultItem> addStream(
    String name,
    Stream<List<int>> data,
    int length,
  ) async {
    final item = VaultItem(
      id: VaultCrypto.randomId(),
      name: name,
      size: length,
      addedAt: DateTime.now(),
    );
    await _api.putStream(
      '/vault/blobs/${item.id}',
      crypto.encryptStream(data, length, _openKey),
      crypto.encryptedLength(length),
    );
    _items = [..._items, item];
    await _saveIndex();
    return item;
  }

  Future<VaultItem> add(String name, Uint8List bytes) async {
    final item = VaultItem(
      id: VaultCrypto.randomId(),
      name: name,
      size: bytes.length,
      addedAt: DateTime.now(),
    );
    await _api.putBytes(
      '/vault/blobs/${item.id}',
      await crypto.encrypt(bytes, _openKey),
    );
    _items = [..._items, item];
    await _saveIndex();
    return item;
  }

  /// Downloads and decrypts a file.
  Future<Uint8List> open(VaultItem item) async =>
      crypto.decrypt(await _api.getBytes('/vault/blobs/${item.id}'), _openKey);

  Future<void> remove(VaultItem item) async {
    await _api.delete('/vault/blobs/${item.id}');
    _items = [
      for (final i in _items)
        if (i.id != item.id) i,
    ];
    await _saveIndex();
  }

  /// Deletes the whole vault (for users who forgot the password: without it there is no recovery).
  Future<void> destroy() async {
    await _api.delete('/vault');
    lock();
  }
}
