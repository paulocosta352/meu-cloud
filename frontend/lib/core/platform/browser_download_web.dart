import 'dart:js_interop';
import 'dart:typed_data';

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

/// Guarda [bytes] que já estão na app (ex.: um ficheiro do cofre desencriptado) com o
/// download do browser.
void saveBytesInBrowser(List<int> bytes, String fileName) {
  final blob = web.Blob(
    [Uint8List.fromList(bytes).toJS].toJS,
    web.BlobPropertyBag(type: 'application/octet-stream'),
  );
  final url = web.URL.createObjectURL(blob);
  final anchor = web.HTMLAnchorElement()
    ..href = url
    ..download = fileName;
  web.document.body!.append(anchor);
  anchor.click();
  anchor.remove();
  web.URL.revokeObjectURL(url);
}
