import 'dart:typed_data';

import 'package:meu_cloud/core/api/api_exception.dart';

import 'fake_api_client.dart';

/// Servidor do cofre em memória, ligado a um [FakeApiClient]: guarda o meta e os blocos
/// (já encriptados, tal como o servidor real) e responde às rotas `/vault`.
class FakeVaultServer {
  FakeVaultServer(this.api) {
    api.responder = _respond;
    api.bytesResponder = _bytes;
  }

  final FakeApiClient api;

  /// O que o servidor tem guardado (`null` = cofre por criar).
  Map<String, dynamic>? meta;
  final Map<String, Uint8List> blobs = {};

  /// Se preenchido, todos os pedidos falham com este erro.
  ApiException? failWith;

  static const _prefix = '/vault/blobs/';

  Future<Map<String, dynamic>> _respond(RecordedRequest r) async {
    if (failWith != null) throw failWith!;
    switch ((r.method, r.path)) {
      case ('GET', '/vault'):
        return {
          'vault': meta == null
              ? null
              : {'meta': meta, 'updatedAt': '2025-01-01T00:00:00.000Z'},
        };
      case ('PUT', '/vault'):
        meta = (r.data! as Map)['meta'] as Map<String, dynamic>;
        return {
          'vault': {'meta': meta},
        };
      case ('DELETE', '/vault'):
        meta = null;
        blobs.clear();
        return {};
      case ('GET', '/vault/blobs'):
        return {
          'blobs': [
            for (final e in blobs.entries)
              {'id': e.key, 'size': e.value.length},
          ],
        };
    }
    if (r.path.startsWith(_prefix)) {
      final id = r.path.substring(_prefix.length);
      if (r.method == 'PUT') {
        blobs[id] = Uint8List.fromList(r.data! as Uint8List);
        return {'id': id, 'size': blobs[id]!.length};
      }
      if (r.method == 'DELETE') {
        blobs.remove(id);
        return {};
      }
    }
    throw StateError('Pedido inesperado: ${r.method} ${r.path}');
  }

  Future<Uint8List> _bytes(RecordedRequest r) async {
    if (failWith != null) throw failWith!;
    final blob = blobs[r.path.substring(_prefix.length)];
    if (blob == null) {
      throw const ApiException(
        code: 'FILE_NOT_FOUND',
        message: 'Não encontrado',
        statusCode: 404,
      );
    }
    return blob;
  }
}
