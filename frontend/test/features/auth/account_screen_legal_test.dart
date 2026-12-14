import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/auth/account_screen.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/legal/legal.dart';

void main() {
  const ana = User(id: 2, username: 'ana', role: 'user');

  Future<void> pumpAccount(
    WidgetTester tester, {
    LegalLoader? legal,
    Future<void> Function()? onLogoutOthers,
  }) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: AccountScreen(
          user: ana,
          onDeleteAccount: (_) async {},
          legal: legal,
          onLogoutOthers: onLogoutOthers,
        ),
      ),
    );
  }

  group('documentos legais no ecrã de conta', () {
    testWidgets('sem loader não há entradas de Termos nem Licença', (
      tester,
    ) async {
      await pumpAccount(tester);
      expect(find.text('Termos e privacidade'), findsNothing);
      expect(find.text('Licença'), findsNothing);
    });

    testWidgets('Termos abre o documento "terms"', (tester) async {
      final asked = <LegalDoc>[];
      await pumpAccount(
        tester,
        legal: (doc, _) async {
          asked.add(doc);
          return '# Texto dos termos';
        },
      );
      await tester.tap(find.text('Termos e privacidade'));
      await tester.pumpAndSettle();
      expect(asked, [LegalDoc.terms]);
      expect(find.text('Texto dos termos'), findsOneWidget);
    });

    testWidgets('Licença abre o documento "license"', (tester) async {
      final asked = <LegalDoc>[];
      await pumpAccount(
        tester,
        legal: (doc, _) async {
          asked.add(doc);
          return '# Texto da licença';
        },
      );
      await tester.tap(find.text('Licença'));
      await tester.pumpAndSettle();
      expect(asked, [LegalDoc.license]);
      expect(find.text('Texto da licença'), findsOneWidget);
    });

    testWidgets('se o texto não carregar mostra o erro e dá para voltar', (
      tester,
    ) async {
      await pumpAccount(
        tester,
        legal: (_, _) async =>
            throw const ApiException(code: 'X', message: 'erro'),
      );
      await tester.tap(find.text('Licença'));
      await tester.pumpAndSettle();
      expect(find.text('Não foi possível carregar o texto.'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(AccountScreen), findsOneWidget);
    });
  });

  group('terminar sessão nos outros aparelhos', () {
    testWidgets('sem callback a entrada não aparece', (tester) async {
      await pumpAccount(tester);
      expect(find.text('Terminar sessão nos outros aparelhos'), findsNothing);
    });

    testWidgets('pede confirmação antes de fazer o que quer que seja', (
      tester,
    ) async {
      var calls = 0;
      await pumpAccount(tester, onLogoutOthers: () async => calls++);
      await tester.tap(find.text('Terminar sessão nos outros aparelhos'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('Todos os outros aparelhos'), findsOneWidget);
      expect(calls, 0);
    });

    testWidgets('cancelar fecha o diálogo e não chama nada', (tester) async {
      var calls = 0;
      await pumpAccount(tester, onLogoutOthers: () async => calls++);
      await tester.tap(find.text('Terminar sessão nos outros aparelhos'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(calls, 0);
      expect(find.text('Sessão terminada nos outros aparelhos'), findsNothing);
    });

    testWidgets('confirmar chama a ação e mostra o sucesso', (tester) async {
      var calls = 0;
      await pumpAccount(tester, onLogoutOthers: () async => calls++);
      await tester.tap(find.text('Terminar sessão nos outros aparelhos'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Terminar'));
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        find.text('Sessão terminada nos outros aparelhos'),
        findsOneWidget,
      );
    });

    testWidgets('se a ação falha mostra o erro e não o sucesso', (
      tester,
    ) async {
      await pumpAccount(
        tester,
        onLogoutOthers: () async =>
            throw const ApiException(code: 'X', message: 'Sem ligação'),
      );
      await tester.tap(find.text('Terminar sessão nos outros aparelhos'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Terminar'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Sem ligação'), findsOneWidget);
      expect(find.text('Sessão terminada nos outros aparelhos'), findsNothing);
    });
  });
}
