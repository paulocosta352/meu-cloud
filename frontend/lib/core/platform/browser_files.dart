/// File/folder picking and drag-and-drop in the browser (web build only).
///
/// Conditional import, as in `browser_download.dart`: outside the browser,
/// [createBrowserFiles] returns `null` and the app uses the regular picker.
library;

export 'browser_files_stub.dart'
    if (dart.library.js_interop) 'browser_files_web.dart';
