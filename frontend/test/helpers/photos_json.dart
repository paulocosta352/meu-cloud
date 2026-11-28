/// JSON de fotos como a API `/photos` o devolve (para os testes).
Map<String, dynamic> photoJson(
  String path, {
  String takenAt = '2019-07-15T12:00:00.000Z',
  String kind = 'image',
  String? mimeType,
  double? lat,
  double? lon,
}) => {
  'path': path,
  'kind': kind,
  'mimeType': mimeType ?? (kind == 'video' ? 'video/mp4' : 'image/jpeg'),
  'takenAt': takenAt,
  'lat': lat,
  'lon': lon,
};

Map<String, dynamic> photosStatusJson(
  String state, {
  int scannedFiles = 0,
  int indexed = 0,
  String? error,
}) => {
  'state': state,
  'scannedFiles': scannedFiles,
  'indexed': indexed,
  'error': error,
  'finishedAt': null,
};
