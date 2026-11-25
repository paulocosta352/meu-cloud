/// Guardar texto no `localStorage` do browser (só existe na versão web).
///
/// Import condicional, como em `browser_download.dart`: no telemóvel usa o "stub".
library;

export 'browser_storage_stub.dart'
    if (dart.library.js_interop) 'browser_storage_web.dart';
