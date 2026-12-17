import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/auth/account_screen.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_token_storage.dart';

void main() {
  const ana = User(id: 2, username: 'ana', role: 'user');

  group('AuthRepository.deleteAccount', () {
    test('envia a password e esquece a sessão', () async {
      final api = FakeApiClient()..currentToken = 't';
      final repo = AuthRepository(api, FakeTokenStorage());
      await repo.deleteAccount('segredo');
      expect(api.requests.single.method, 'POST');
      expect(api.requests.single.path, '/auth/delete-account');
      expect(api.requests.single.data, {'currentPassword': 'segredo'});
      expect(api.currentToken, isNull);
    });
  });

  group('ecrã "A minha conta"', () {
    late List<String> attempts;
    late Future<void> Function(String) onDelete;

    Future<void> openDialog(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      AccountScreen(user: ana, onDeleteAccount: onDelete),
                ),
              ),
              child: const Text('início'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('início'));
      await tester.pumpAndSettle();
      expect(find.text('ana'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Apagar conta'));
      await tester.pumpAndSettle();
    }

    setUp(() => attempts = []);

    testWidgets('password errada: o erro aparece e pode tentar outra vez', (
      tester,
    ) async {
      onDelete = (password) async {
        attempts.add(password);
        throw const ApiException(
          code: 'INVALID_CURRENT_PASSWORD',
          message: 'A password atual está errada',
        );
      };
      await openDialog(tester);

      // Without a password the server isn't even called.
      await tester.tap(find.widgetWithText(FilledButton, 'Apagar conta').last);
      await tester.pumpAndSettle();
      expect(find.text('Escreve a tua password'), findsOneWidget);
      expect(attempts, isEmpty);

      await tester.enterText(find.byType(TextField), 'errada');
      await tester.tap(find.widgetWithText(FilledButton, 'Apagar conta').last);
      await tester.pumpAndSettle();
      expect(attempts, ['errada']);
      expect(find.text('A password atual está errada'), findsOneWidget);
      expect(find.text('Apagar a conta de vez?'), findsOneWidget);
    });

    testWidgets('com a password certa: apaga e volta ao primeiro ecrã', (
      tester,
    ) async {
      onDelete = (password) async => attempts.add(password);
      await openDialog(tester);
      await tester.enterText(find.byType(TextField), 'certa');
      await tester.tap(find.widgetWithText(FilledButton, 'Apagar conta').last);
      await tester.pumpAndSettle();
      expect(attempts, ['certa']);
      expect(find.byType(AccountScreen), findsNothing);
      expect(find.text('início'), findsOneWidget);
    });
  });

  group('exportar os meus dados', () {
    testWidgets('sem onExport não aparece', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: AccountScreen(user: ana, onDeleteAccount: (_) async {}),
        ),
      );
      expect(find.text('Exportar os meus dados'), findsNothing);
    });

    testWidgets('tocar chama onExport', (tester) async {
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: AccountScreen(
            user: ana,
            onDeleteAccount: (_) async {},
            onExport: (_) async => calls++,
          ),
        ),
      );
      await tester.tap(find.text('Exportar os meus dados'));
      await tester.pump();
      expect(calls, 1);
    });
  });
}
