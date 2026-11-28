import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../../core/api/api_client.dart';
import 'vault_crypto.dart';

/// Um ficheiro no cofre (como fica na lista encriptada).
class VaultItem {
  const VaultItem({
    required this.id,
    required this.name,
    required this.size,
    required this.addedAt,
  });

  /// Nome do bloco no servidor (ao acaso).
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

/// O cofre: tudo é encriptado aqui antes de ir para o servidor ([VaultCrypto]).
///
/// No servidor ficam: os dados da chave (`/vault`), a lista dos ficheiros encriptada (bloco
/// "index") e um bloco encriptado por ficheiro, com um nome ao acaso.
class VaultRepository {
  VaultRepository(this._api, {VaultCrypto? crypto})
    : crypto = crypto ?? VaultCrypto();

  final ApiClient _api;
  final VaultCrypto crypto;

  static const _indexBlob = 'index';

  /// Chave do cofre aberto (só na memória; `null` = fechado).
  SecretKey? _key;
  List<VaultItem> _items = const [];

  bool get isOpen => _key != null;
  List<VaultItem> get items => List.unmodifiable(_items);

  /// Os dados do cofre no servidor (`null` = ainda não foi criado).
  Future<VaultMetaData?> meta() async {
    final data = await _api.get('/vault');
    final vault = data['vault'] as Map<String, dynamic>?;
    if (vault == null) return null;
    return VaultMetaData.fromJson(vault['meta'] as Map<String, dynamic>);
  }

  /// Cria o cofre com a [password] (e fica aberto, vazio).
  Future<void> create(String password) async {
    final (meta, key) = await crypto.create(password);
    await _api.put('/vault', data: {'meta': meta.toJson()});
    _key = key;
    _items = [];
    await _saveIndex();
  }

  /// Abre o cofre. Lança [WrongVaultPassword] se a password não for a certa.
  Future<void> unlock(String password, VaultMetaData meta) async {
    final key = await crypto.unlock(password, meta);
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
    _items = items;
  }

  /// Fecha o cofre: a chave sai da memória.
  void lock() {
    _key = null;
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

  /// Encripta e guarda um ficheiro.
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

  /// Descarrega e desencripta um ficheiro.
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

  /// Apaga o cofre todo (para quem esqueceu a password: sem ela não há recuperação).
  Future<void> destroy() async {
    await _api.delete('/vault');
    lock();
  }
}
