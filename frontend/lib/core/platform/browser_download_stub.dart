/// Nothing to do outside the browser (mobile uses a different path).
void startBrowserDownload(Uri url, String fileName) {
  throw UnsupportedError('Só disponível na versão web');
}

/// Nothing to do outside the browser (mobile saves with the FilePicker).
void saveBytesInBrowser(List<int> bytes, String fileName) {
  throw UnsupportedError('Só disponível na versão web');
}
