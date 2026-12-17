/// JSON of a file request, as returned by the server.
Map<String, dynamic> requestJson({
  int id = 1,
  String space = 'personal',
  String path = 'Casamento',
  String title = 'Fotos',
  bool hasPassword = false,
  String? expiresAt = '2026-12-03T10:00:00.000Z',
}) => {
  'id': id,
  'token': '$id.abc',
  'space': space,
  'path': path,
  'title': title,
  'hasPassword': hasPassword,
  'createdAt': '2026-11-26T10:00:00.000Z',
  'expiresAt': expiresAt,
};
