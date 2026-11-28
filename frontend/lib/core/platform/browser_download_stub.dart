/// Fora do browser não há nada a fazer (o telemóvel usa outro caminho).
void startBrowserDownload(Uri url, String fileName) {
  throw UnsupportedError('Só disponível na versão web');
}

/// Fora do browser não há nada a fazer (o telemóvel guarda com o FilePicker).
void saveBytesInBrowser(List<int> bytes, String fileName) {
  throw UnsupportedError('Só disponível na versão web');
}
