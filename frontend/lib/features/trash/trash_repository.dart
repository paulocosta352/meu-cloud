import '../../core/api/api_client.dart';
import '../files/file_entry.dart';

/// Um item no Lixo (espelha a API).
class TrashItem {
  const TrashItem({
    required this.id,
    required this.name,
    required this.originalPath,
    required this.isFolder,
    required this.size,
    required this.files,
    required this.deletedAt,
    required this.expiresAt,
  });

  final int id;
  final String name;
  final String originalPath;
  final bool isFolder;
  final int size;
  final int files;
  final DateTime deletedAt;
  final DateTime expiresAt;

  /// Pasta onde estava ("" = raiz).
  String get originalFolder {
    final i = originalPath.lastIndexOf('/');
    return i < 0 ? '' : originalPath.substring(0, i);
  }

  /// Quanto falta para ser apagado de vez (nunca negativo).
  Duration timeLeft(DateTime now) {
    final left = expiresAt.difference(now);
    return left.isNegative ? Duration.zero : left;
  }

  factory TrashItem.fromJson(Map<String, dynamic> json) => TrashItem(
    id: json['id'] as int,
    name: json['name'] as String,
    originalPath: json['originalPath'] as String,
    isFolder: json['type'] == 'folder',
    size: json['size'] as int,
    files: json['files'] as int,
    deletedAt: DateTime.parse(json['deletedAt'] as String),
    expiresAt: DateTime.parse(json['expiresAt'] as String),
  );
}

/// O conteúdo do Lixo e o prazo até os itens saírem de vez.
class TrashListing {
  const TrashListing(this.items, this.retentionHours);

  final List<TrashItem> items;

  /// Horas no Lixo antes de serem apagados (null = servidor antigo, não disse).
  final int? retentionHours;
}

/// Lixo de um espaço: listar, restaurar, apagar de vez e esvaziar.
class TrashRepository {
  TrashRepository(this._api);

  final ApiClient _api;

  Future<TrashListing> list(Space space) async {
    final data = await _api.get('/trash', query: {'space': space.name});
    return TrashListing(
      (data['items'] as List<dynamic>)
          .map((e) => TrashItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      (data['retentionHours'] as num?)?.toInt(),
    );
  }

  /// Devolve os itens ao sítio original. Retorna os caminhos onde ficaram.
  Future<List<String>> restore(Space space, List<int> ids) async {
    final data = await _api.post(
      '/trash/restore',
      query: {'space': space.name},
      data: {'ids': ids},
    );
    return (data['restored'] as List<dynamic>)
        .map((e) => (e as Map<String, dynamic>)['path'] as String)
        .toList();
  }

  Future<void> deletePermanently(Space space, List<int> ids) async {
    await _api.post(
      '/trash/delete',
      query: {'space': space.name},
      data: {'ids': ids},
    );
  }

  Future<void> empty(Space space) async {
    await _api.delete('/trash', query: {'space': space.name});
  }
}
