/// Descarregar pelo browser (só existe na versão web).
///
/// Import condicional: no telemóvel usa a versão "stub" (não faz nada); no browser usa
/// a versão web. Assim o resto da app não precisa de saber em que plataforma corre.
library;

export 'browser_download_stub.dart'
    if (dart.library.js_interop) 'browser_download_web.dart';
