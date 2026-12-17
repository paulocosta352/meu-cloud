// No localStorage outside the browser: should never be called.

String? browserStorageRead(String key) =>
    throw UnsupportedError('localStorage só existe no browser');

void browserStorageWrite(String key, String value) =>
    throw UnsupportedError('localStorage só existe no browser');

void browserStorageDelete(String key) =>
    throw UnsupportedError('localStorage só existe no browser');
