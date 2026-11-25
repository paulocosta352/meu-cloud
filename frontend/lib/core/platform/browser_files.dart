/// Escolher ficheiros/pastas e arrastar-e-largar, no browser (só na versão web).
///
/// Import condicional, como em `browser_download.dart`: fora do browser,
/// [createBrowserFiles] devolve `null` e a app usa o seletor normal.
library;

export 'browser_files_stub.dart'
    if (dart.library.js_interop) 'browser_files_web.dart';
