import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/features/files/file_entry.dart';
import 'package:meu_cloud/features/files/media_viewer_screen.dart';

FileEntry _entry(String name, String mime) => FileEntry(
  name: name,
  path: 'fotos/$name',
  isFolder: false,
  size: 10,
  mimeType: mime,
  modifiedAt: DateTime(2026),
);

void main() {
  final entries = [
    _entry('a.jpg', 'image/jpeg'),
    _entry('b.jpg', 'image/jpeg'),
    _entry('c.pdf', 'application/pdf'),
    _entry('d.mp4', 'video/mp4'),
  ];
  late List<String> resolved;
  late List<String> downloaded;

  Future<void> pump(WidgetTester tester, {int initial = 0, Size? size}) async {
    resolved = [];
    downloaded = [];
    if (size != null) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }
    await tester.pumpWidget(
      MaterialApp(
        home: MediaViewerScreen(
          entries: entries,
          initialIndex: initial,
          resolve: (e) async {
            resolved.add(e.name);
            return (
              url: Uri.parse('http://fake/view?path=${e.path}'),
              headers: const {'Authorization': 'Bearer t'},
            );
          },
          onDownload: (e) => downloaded.add(e.name),
          pdfBuilder: (source) => Text('PDF ${source.url.query}'),
        ),
      ),
    );
    await tester.pump();
  }

  test('o que se consegue mostrar: fotos, vídeos e PDFs', () {
    expect(MediaViewerScreen.canShow(_entry('a.jpg', 'image/jpeg')), isTrue);
    expect(
      MediaViewerScreen.canShow(_entry('a.pdf', 'application/pdf')),
      isTrue,
    );
    expect(MediaViewerScreen.canShow(_entry('a.mp4', 'video/mp4')), isTrue);
    expect(
      MediaViewerScreen.canShow(_entry('a.zip', 'application/zip')),
      isFalse,
    );
  });

  testWidgets('abre no ficheiro tocado e mostra a posição', (tester) async {
    await pump(tester, initial: 1);
    expect(find.text('b.jpg'), findsOneWidget);
    expect(find.text('2 de 4'), findsOneWidget);
    // Only requests the URL of the page that is shown.
    expect(resolved, ['b.jpg']);
  });

  testWidgets('deslizar para o lado passa ao seguinte', (tester) async {
    await pump(tester);
    await tester.fling(find.byType(PageView), const Offset(-600, 0), 2000);
    await tester.pumpAndSettle();
    expect(find.text('b.jpg'), findsOneWidget);
    expect(find.text('2 de 4'), findsOneWidget);
  });

  testWidgets('setas do teclado (web/computador)', (tester) async {
    await pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text('2 de 4'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('1 de 4'), findsOneWidget);
    // On the first one, ← does nothing.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('1 de 4'), findsOneWidget);
  });

  testWidgets('ecrã largo: botões Anterior/Seguinte', (tester) async {
    await pump(tester, size: const Size(1200, 800));
    expect(find.byTooltip('Anterior'), findsNothing); // it's the first one
    await tester.tap(find.byTooltip('Seguinte'));
    await tester.pumpAndSettle();
    expect(find.text('2 de 4'), findsOneWidget);
    expect(find.byTooltip('Anterior'), findsOneWidget);
  });

  testWidgets('duplo toque faz zoom; com zoom, deslizar não muda de foto', (
    tester,
  ) async {
    await pump(tester);
    final photo = find.byType(InteractiveViewer);
    await tester.tap(photo);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(photo);
    await tester.pumpAndSettle();
    expect(
      tester.widget<PageView>(find.byType(PageView)).physics,
      isA<NeverScrollableScrollPhysics>(),
    );
    // Double tap again: back to normal and swiping works again.
    await tester.tap(photo);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(photo);
    await tester.pumpAndSettle();
    expect(
      tester.widget<PageView>(find.byType(PageView)).physics,
      isA<PageScrollPhysics>(),
    );
  });

  testWidgets('PDF é mostrado dentro da app', (tester) async {
    await pump(tester, initial: 2);
    await tester.pumpAndSettle();
    expect(find.text('PDF path=fotos/c.pdf'), findsOneWidget);
  });

  testWidgets('vídeo: botão para abrir o leitor', (tester) async {
    await pump(tester, initial: 3);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Ver vídeo'), findsOneWidget);
  });

  testWidgets('descarregar o ficheiro atual', (tester) async {
    await pump(tester, initial: 1);
    await tester.tap(find.byTooltip('Descarregar'));
    expect(downloaded, ['b.jpg']);
  });

  testWidgets('erro ao obter o endereço: mensagem em vez de rebentar', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaViewerScreen(
          entries: entries,
          initialIndex: 0,
          resolve: (_) async => throw Exception('sem rede'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Não foi possível abrir este ficheiro'), findsOneWidget);
  });
}
