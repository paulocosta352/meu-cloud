import 'package:web/web.dart' as web;

String? browserStorageRead(String key) => web.window.localStorage.getItem(key);

void browserStorageWrite(String key, String value) =>
    web.window.localStorage.setItem(key, value);

void browserStorageDelete(String key) =>
    web.window.localStorage.removeItem(key);
