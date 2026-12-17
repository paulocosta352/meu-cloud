/// Downloading through the browser (web build only).
///
/// Conditional import: on mobile it uses the "stub" version (a no-op); in the browser it
/// uses the web version. The rest of the app doesn't need to know which platform it runs on.
library;

export 'browser_download_stub.dart'
    if (dart.library.js_interop) 'browser_download_web.dart';
