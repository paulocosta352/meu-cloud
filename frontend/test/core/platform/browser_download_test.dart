import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/platform/browser_download.dart';
import 'package:meu_cloud/core/platform/browser_download_stub.dart' as stub;

void main() {
  group('startBrowserDownload fora do browser', () {
    test('o stub lança UnsupportedError', () {
      expect(
        () => stub.startBrowserDownload(Uri.parse('http://x/a'), 'a.txt'),
        throwsUnsupportedError,
      );
    });

    test('o import condicional usa o stub nos testes (VM)', () {
      expect(
        () => startBrowserDownload(Uri.parse('http://x/a'), 'a.txt'),
        throwsUnsupportedError,
      );
    });
  });
}
