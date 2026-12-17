import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/ui/draft_guard.dart';

void main() {
  var dirty = false;

  setUp(() => dirty = false);

  Future<void> pumpForm(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => DraftGuard(
                    isDirty: () => dirty,
                    child: const Scaffold(body: Text('formulário')),
                  ),
                ),
              ),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('formulário'), findsOneWidget);
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  testWidgets('sem alterações, voltar sai logo sem perguntar', (tester) async {
    await pumpForm(tester);
    await back(tester);
    expect(find.text('formulário'), findsNothing);
    expect(find.text('Descartar o que escreveste?'), findsNothing);
  });

  testWidgets('com alterações, voltar pede confirmação e fica no ecrã', (
    tester,
  ) async {
    await pumpForm(tester);
    dirty = true;
    await back(tester);
    expect(find.text('Descartar o que escreveste?'), findsOneWidget);
    expect(find.text('formulário'), findsOneWidget);
  });

  testWidgets('"Continuar a editar" fecha o diálogo e mantém o ecrã', (
    tester,
  ) async {
    await pumpForm(tester);
    dirty = true;
    await back(tester);
    await tester.tap(find.text('Continuar a editar'));
    await tester.pumpAndSettle();
    expect(find.text('Descartar o que escreveste?'), findsNothing);
    expect(find.text('formulário'), findsOneWidget);
  });

  testWidgets('"Descartar" fecha o diálogo e sai do ecrã', (tester) async {
    await pumpForm(tester);
    dirty = true;
    await back(tester);
    await tester.tap(find.text('Descartar'));
    await tester.pumpAndSettle();
    expect(find.text('formulário'), findsNothing);
    expect(find.text('abrir'), findsOneWidget);
  });

  testWidgets('tocar fora do diálogo não descarta', (tester) async {
    await pumpForm(tester);
    dirty = true;
    await back(tester);
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    expect(find.text('formulário'), findsOneWidget);
  });
}
