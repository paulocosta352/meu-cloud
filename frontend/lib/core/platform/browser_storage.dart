/// Storing text in the browser's `localStorage` (web build only).
///
/// Conditional import, as in `browser_download.dart`: mobile uses the "stub".
library;

export 'browser_storage_stub.dart'
    if (dart.library.js_interop) 'browser_storage_web.dart';
