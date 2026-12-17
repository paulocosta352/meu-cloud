import '../files/file_entry.dart';

/// A photo or video from the index (mirrors the `/photos` API).
class PhotoItem {
  const PhotoItem({
    required this.path,
    required this.isVideo,
    required this.mimeType,
    required this.takenAt,
    this.lat,
    this.lon,
  });

  final String path;
  final bool isVideo;
  final String mimeType;

  /// When it was taken (EXIF) or the file date.
  final DateTime takenAt;
  final double? lat;
  final double? lon;

  bool get hasLocation => lat != null && lon != null;

  String get name => path.split('/').last;

  /// As a regular file, for thumbnails and the viewer.
  FileEntry toEntry() => FileEntry(
    name: name,
    path: path,
    isFolder: false,
    modifiedAt: takenAt,
    mimeType: mimeType,
  );

  factory PhotoItem.fromJson(Map<String, dynamic> j) => PhotoItem(
    path: j['path'] as String,
    isVideo: j['kind'] == 'video',
    mimeType:
        j['mimeType'] as String? ??
        (j['kind'] == 'video' ? 'video/mp4' : 'image/jpeg'),
    takenAt: DateTime.parse(j['takenAt'] as String),
    lat: (j['lat'] as num?)?.toDouble(),
    lon: (j['lon'] as num?)?.toDouble(),
  );
}

/// A month with photos.
class PhotoMonth {
  const PhotoMonth(this.year, this.month, this.count);

  final int year;
  final int month;
  final int count;
}

/// Photo index status.
class PhotosStatus {
  const PhotosStatus({
    required this.state,
    this.scannedFiles = 0,
    this.indexed = 0,
    this.error,
  });

  /// idle, scanning, done, failed.
  final String state;
  final int scannedFiles;
  final int indexed;
  final String? error;

  bool get scanning => state == 'scanning';

  factory PhotosStatus.fromJson(Map<String, dynamic> j) => PhotosStatus(
    state: j['state'] as String? ?? 'idle',
    scannedFiles: (j['scannedFiles'] as num?)?.toInt() ?? 0,
    indexed: (j['indexed'] as num?)?.toInt() ?? 0,
    error: j['error'] as String?,
  );
}
