import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Asks the browser to download [url] (a signed link that doesn't need the token
/// in a header). The browser handles the download itself: no size limit, and with its
/// own progress bar.
void startBrowserDownload(Uri url, String fileName) {
  final anchor = web.HTMLAnchorElement()
    ..href = url.toString()
    ..download = fileName;
  web.document.body!.append(anchor);
  anchor.click();
  anchor.remove();
}

/// Saves [bytes] already in the app (e.g. a decrypted vault file) using the
/// browser's download.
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
