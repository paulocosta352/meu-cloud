/// The server's two spaces.
enum Space { personal, shared }

/// A file or folder, as returned by the API.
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

  /// Folders: how many items they contain (to warn before deleting).
  final int? itemCount;

  /// Containing folder ("" = space root). Useful in search results.
  String get parentFolder {
    final i = path.lastIndexOf('/');
    return i < 0 ? '' : path.substring(0, i);
  }

  /// Folders with content (deleting takes everything inside).
  bool get isNonEmptyFolder => isFolder && (itemCount ?? 0) > 0;

  bool get isImage => mimeType?.startsWith('image/') ?? false;
  bool get isVideo => mimeType?.startsWith('video/') ?? false;
  bool get isPdf => mimeType == 'application/pdf';

  /// The server can generate a thumbnail (photos and videos).
  bool get hasPreview => isImage || isVideo;

  /// Lowercase extension without the dot ("" if none), for sorting by type.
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
