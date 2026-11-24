import 'package:web/web.dart' as web;

/// Pede ao browser para descarregar [url] (um link assinado, que não precisa do token
/// no cabeçalho). O próprio browser trata do download: sem limite de tamanho e com a
/// barra de progresso dele.
void startBrowserDownload(Uri url, String fileName) {
  final anchor = web.HTMLAnchorElement()
    ..href = url.toString()
    ..download = fileName;
  web.document.body!.append(anchor);
  anchor.click();
  anchor.remove();
}
