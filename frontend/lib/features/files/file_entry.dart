/// Os dois espaços do servidor.
enum Space { personal, shared }

/// Um ficheiro ou pasta, tal como a API o devolve.
class FileEntry {
  const FileEntry({
    required this.name,
    required this.path,
    required this.isFolder,
    required this.modifiedAt,
    this.size,
    this.mimeType,
    this.itemCount,
  });

  final String name;
  final String path;
  final bool isFolder;
  final int? size;
  final String? mimeType;
  final DateTime modifiedAt;

  /// Pastas: quantos itens têm dentro (para avisar antes de apagar).
  final int? itemCount;

  /// Pastas com conteúdo (apagar leva tudo o que está dentro).
  bool get isNonEmptyFolder => isFolder && (itemCount ?? 0) > 0;

  bool get isImage => mimeType?.startsWith('image/') ?? false;
  bool get isVideo => mimeType?.startsWith('video/') ?? false;

  /// O servidor consegue gerar uma miniatura (fotos e vídeos).
  bool get hasPreview => isImage || isVideo;

  /// Extensão em minúsculas, sem ponto ("" se não tiver), para ordenar por tipo.
  String get extension {
    final i = name.lastIndexOf('.');
    return isFolder || i <= 0 ? '' : name.substring(i + 1).toLowerCase();
  }

  factory FileEntry.fromJson(Map<String, dynamic> json) => FileEntry(
    name: json['name'] as String,
    path: json['path'] as String,
    isFolder: json['type'] == 'folder',
    size: json['size'] as int?,
    mimeType: json['mimeType'] as String?,
    modifiedAt: DateTime.parse(json['modifiedAt'] as String),
    itemCount: json['itemCount'] as int?,
  );
}
