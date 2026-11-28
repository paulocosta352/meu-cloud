/// JSON de exemplo da API `/analysis`, partilhado pelos testes.
Map<String, dynamic> analyzedFileJson(
  String path,
  int size, {
  String modifiedAt = '2026-01-01T10:00:00.000Z',
}) => {'path': path, 'size': size, 'modifiedAt': modifiedAt};

Map<String, dynamic> duplicateGroupJson(
  int size,
  List<Map<String, dynamic>> files,
) => {'size': size, 'wastedBytes': size * (files.length - 1), 'files': files};

Map<String, dynamic> analysisResultJson({
  int totalBytes = 3000,
  int totalFiles = 4,
  Map<String, dynamic>? byKind,
  List<Map<String, dynamic>>? largest,
  List<Map<String, dynamic>>? oldest,
  List<Map<String, dynamic>> duplicates = const [],
  int? duplicateBytes,
}) => {
  'totalBytes': totalBytes,
  'totalFiles': totalFiles,
  'byKind':
      byKind ??
      {
        'image': {'bytes': 2000, 'files': 2},
        'document': {'bytes': 1000, 'files': 2},
        'video': {'bytes': 0, 'files': 0},
        'audio': {'bytes': 0, 'files': 0},
        'archive': {'bytes': 0, 'files': 0},
        'other': {'bytes': 0, 'files': 0},
      },
  'largest': largest ?? [analyzedFileJson('fotos/grande.jpg', 1500)],
  'oldest':
      oldest ??
      [
        analyzedFileJson(
          'velho.txt',
          10,
          modifiedAt: '2020-02-03T10:00:00.000Z',
        ),
      ],
  'duplicates': duplicates,
  'duplicateBytes':
      duplicateBytes ??
      duplicates.fold<int>(0, (s, g) => s + (g['wastedBytes'] as int)),
  'finishedAt': '2026-11-28T12:00:00.000Z',
};

Map<String, dynamic> analysisStatusJson(
  String state, {
  int scannedFiles = 0,
  int hashedBytes = 0,
  int bytesToHash = 0,
  String? error,
  Map<String, dynamic>? result,
}) => {
  'state': state,
  'scannedFiles': scannedFiles,
  'hashedBytes': hashedBytes,
  'bytesToHash': bytesToHash,
  'error': error,
  'result': result,
};
