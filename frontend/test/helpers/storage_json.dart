/// Resposta de exemplo de GET /storage.
Map<String, dynamic> storageJson({
  bool admin = false,
  int? cloudQuota,
  int? myQuota,
  int? anaQuota,
}) => {
  'location': {if (admin) 'path': '/mnt/cloud', 'available': true},
  'disk': {
    'totalBytes': 1000 * 1024 * 1024,
    'freeBytes': 600 * 1024 * 1024,
    'usedBytes': 400 * 1024 * 1024,
  },
  'cloud': {
    'usedBytes': 150 * 1024 * 1024,
    'files': 42,
    'personalBytes': 100 * 1024 * 1024,
    'sharedBytes': 50 * 1024 * 1024,
    'sharedFiles': 10,
    'users': 2,
    'quotaBytes': cloudQuota,
  },
  'me': {'bytes': 80 * 1024 * 1024, 'files': 30, 'quotaBytes': myQuota},
  if (admin)
    'users': [
      {
        'id': 1,
        'username': 'paulo',
        'bytes': 80 * 1024 * 1024,
        'files': 30,
        'quotaBytes': myQuota,
      },
      {
        'id': 2,
        'username': 'ana',
        'bytes': 20 * 1024 * 1024,
        'files': 2,
        'quotaBytes': anaQuota,
      },
    ],
  'computedAt': '2026-11-25T12:00:00Z',
};
