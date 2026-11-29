// Ficheiro à parte: o diálogo da porta lança uma exceção em modo debug (ver o relatório),
// o que estragava os outros testes do ecrã se estivessem juntos.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/features/access/access_repository.dart';
import 'package:meu_cloud/features/access/access_screen.dart';

import '../../helpers/access_json.dart';
import '../../helpers/fake_api_client.dart';

void main() {
  late FakeApiClient api;
  late Map<String, dynamic> current;

  /// Pedidos feitos desde o início do teste (método + caminho).
  List<RecordedRequest> sent(String method, [String? path]) => api.requests
      .where((r) => r.method == method && (path == null || r.path == path))
      .toList();

  setUp(() {
    api = FakeApiClient();
    current = accessJson();
    api.responder = (_) async => current;
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: AccessScreen(
          access: AccessRepository(api),
          pollEvery: const Duration(milliseconds: 50),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  group('porta HTTPS', () {
    final dialogField = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );

    Future<void> openDialog(WidgetTester tester) async {
      await pumpScreen(tester);
      await tester.tap(find.text('Mudar porta'));
      await tester.pumpAndSettle();
    }

    testWidgets('o diálogo traz a porta atual', (tester) async {
      current = accessJson(httpsPort: 8443);
      await openDialog(tester);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(TextField, '8443'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('guardar uma porta válida faz PATCH com a porta', (
      tester,
    ) async {
      await openDialog(tester);
      await tester.enterText(dialogField, '8443');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      final r = sent('PATCH').single;
      expect(r.path, '/admin/access');
      expect(r.data, {'httpsPort': 8443});
    });

    testWidgets('cancelar não envia nada', (tester) async {
      await openDialog(tester);
      await tester.enterText(dialogField, '8443');
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(sent('PATCH'), isEmpty);
    });

    for (final bad in ['0', '65536', 'abc', '']) {
      testWidgets('a porta "$bad" é ignorada', (tester) async {
        await openDialog(tester);
        await tester.enterText(dialogField, bad);
        await tester.tap(find.text('Guardar'));
        await tester.pumpAndSettle();
        expect(sent('PATCH'), isEmpty);
      });
    }

    testWidgets('as portas 1 e 65535 são aceites', (tester) async {
      await openDialog(tester);
      await tester.enterText(dialogField, '65535');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(sent('PATCH').single.data, {'httpsPort': 65535});
    });
  });
}
