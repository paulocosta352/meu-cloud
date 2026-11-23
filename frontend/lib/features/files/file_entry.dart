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
  });

  final String name;
  final String path;
  final bool isFolder;
  final int? size;
  final String? mimeType;
  final DateTime modifiedAt;

  bool get isImage => mimeType?.startsWith('image/') ?? false;
  bool get isVideo => mimeType?.startsWith('video/') ?? false;

  factory FileEntry.fromJson(Map<String, dynamic> json) => FileEntry(
        name: json['name'] as String,
        path: json['path'] as String,
        isFolder: json['type'] == 'folder',
        size: json['size'] as int?,
        mimeType: json['mimeType'] as String?,
        modifiedAt: DateTime.parse(json['modifiedAt'] as String),
      );
}