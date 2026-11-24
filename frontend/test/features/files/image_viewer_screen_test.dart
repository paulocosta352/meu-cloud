import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/features/files/image_viewer_screen.dart';

void main() {
  final url = Uri.parse(
    'http://fake/api/v1/files/view?space=personal&path=fotos%2Fpraia.jpg',
  );
  const headers = {'Authorization': 'Bearer tok'};

  Future<void> pumpViewer(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      home: ImageViewerScreen(title: 'praia.jpg', url: url, headers: headers),
    ),
  );

  testWidgets('mostra o nome do ficheiro como título', (tester) async {
    await pumpViewer(tester);
    expect(find.widgetWithText(AppBar, 'praia.jpg'), findsOneWidget);
  });

  testWidgets('pede a imagem ao URL certo com os headers de autenticação', (
    tester,
  ) async {
    await pumpViewer(tester);
    final image = tester.widget<Image>(find.byType(Image));
    final provider = image.image as NetworkImage;
    expect(provider.url, url.toString());
    expect(provider.headers, headers);
  });

  testWidgets('a imagem está dentro de um InteractiveViewer com zoom', (
    tester,
  ) async {
    await pumpViewer(tester);
    expect(
      find.descendant(
        of: find.byType(InteractiveViewer),
        matching: find.byType(Image),
      ),
      findsOneWidget,
    );
    expect(
      tester.widget<InteractiveViewer>(find.byType(InteractiveViewer)).maxScale,
      5,
    );
  });

  testWidgets('mostra a mensagem de erro quando a imagem não carrega', (
    tester,
  ) async {
    // Nos testes de widget os pedidos HTTP falham sempre (resposta 400).
    await pumpViewer(tester);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    expect(find.text('Não foi possível abrir a imagem'), findsOneWidget);
  });
}
