/// Resultado da análise de espaço (espelha a API `/analysis`).
library;

enum FileKind { image, video, audio, document, archive, other }

class AnalyzedFile {
  const AnalyzedFile({
    required this.path,
    required this.size,
    required this.modifiedAt,
  });

  final String path;
  final int size;
  final DateTime modifiedAt;

  String get name => path.split('/').last;

  /// Pasta onde está ('' = raiz).
  String get folder {
    final i = path.lastIndexOf('/');
    return i < 0 ? '' : path.substring(0, i);
  }

  factory AnalyzedFile.fromJson(Map<String, dynamic> j) => AnalyzedFile(
    path: j['path'] as String,
    size: (j['size'] as num).toInt(),
    modifiedAt: DateTime.parse(j['modifiedAt'] as String),
  );
}

class DuplicateGroup {
  const DuplicateGroup({
    required this.size,
    required this.wastedBytes,
    required this.files,
  });

  final int size;
  final int wastedBytes;

  /// Do mais antigo para o mais recente (o primeiro é o "original" mais provável).
  final List<AnalyzedFile> files;

  factory DuplicateGroup.fromJson(Map<String, dynamic> j) => DuplicateGroup(
    size: (j['size'] as num).toInt(),
    wastedBytes: (j['wastedBytes'] as num).toInt(),
    files: [
      for (final f in j['files'] as List)
        AnalyzedFile.fromJson(f as Map<String, dynamic>),
    ],
  );
}

class KindUsage {
  const KindUsage(this.bytes, this.files);

  final int bytes;
  final int files;
}

class AnalysisResult {
  const AnalysisResult({
    required this.totalBytes,
    required this.totalFiles,
    required this.byKind,
    required this.largest,
    required this.oldest,
    required this.duplicates,
    required this.duplicateBytes,
    required this.finishedAt,
  });

  final int totalBytes;
  final int totalFiles;
  final Map<FileKind, KindUsage> byKind;
  final List<AnalyzedFile> largest;
  final List<AnalyzedFile> oldest;
  final List<DuplicateGroup> duplicates;
  final int duplicateBytes;
  final DateTime finishedAt;

  factory AnalysisResult.fromJson(Map<String, dynamic> j) {
    final kinds = (j['byKind'] as Map<String, dynamic>?) ?? const {};
    List<AnalyzedFile> files(String key) => [
      for (final f in j[key] as List)
        AnalyzedFile.fromJson(f as Map<String, dynamic>),
    ];
    return AnalysisResult(
      totalBytes: (j['totalBytes'] as num).toInt(),
      totalFiles: (j['totalFiles'] as num).toInt(),
      byKind: {
        for (final k in FileKind.values)
          k: KindUsage(
            ((kinds[k.name] as Map?)?['bytes'] as num? ?? 0).toInt(),
            ((kinds[k.name] as Map?)?['files'] as num? ?? 0).toInt(),
          ),
      },
      largest: files('largest'),
      oldest: files('oldest'),
      duplicates: [
        for (final g in j['duplicates'] as List)
          DuplicateGroup.fromJson(g as Map<String, dynamic>),
      ],
      duplicateBytes: (j['duplicateBytes'] as num).toInt(),
      finishedAt: DateTime.parse(j['finishedAt'] as String),
    );
  }
}

class AnalysisStatus {
  const AnalysisStatus({
    required this.state,
    this.scannedFiles = 0,
    this.hashedBytes = 0,
    this.bytesToHash = 0,
    this.error,
    this.result,
  });

  /// idle, scanning, hashing, done, failed.
  final String state;
  final int scannedFiles;
  final int hashedBytes;
  final int bytesToHash;
  final String? error;
  final AnalysisResult? result;

  bool get running => state == 'scanning' || state == 'hashing';

  factory AnalysisStatus.fromJson(Map<String, dynamic> j) => AnalysisStatus(
    state: j['state'] as String? ?? 'idle',
    scannedFiles: (j['scannedFiles'] as num?)?.toInt() ?? 0,
    hashedBytes: (j['hashedBytes'] as num?)?.toInt() ?? 0,
    bytesToHash: (j['bytesToHash'] as num?)?.toInt() ?? 0,
    error: j['error'] as String?,
    result: j['result'] == null
        ? null
        : AnalysisResult.fromJson(j['result'] as Map<String, dynamic>),
  );
}

/// Uma subpasta com o espaço que ocupa.
class FolderUsage {
  const FolderUsage(this.path, this.bytes, this.files);

  final String path;
  final int bytes;
  final int files;

  String get name => path.split('/').last;
}
