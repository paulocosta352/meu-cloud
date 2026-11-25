// Fora do browser não há localStorage: nunca deve ser chamado.

String? browserStorageRead(String key) =>
    throw UnsupportedError('localStorage só existe no browser');

void browserStorageWrite(String key, String value) =>
    throw UnsupportedError('localStorage só existe no browser');

void browserStorageDelete(String key) =>
    throw UnsupportedError('localStorage só existe no browser');
