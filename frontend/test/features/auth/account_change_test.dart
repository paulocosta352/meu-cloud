import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/auth/account_screen.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_token_storage.dart';

void main() {
  const ana = User(id: 2, username: 'ana', role: 'user');

  group('AuthRepository', () {
    test('changePassword envia as passwords e guarda o token novo', () async {
      final api = FakeApiClient()..currentToken = 'velho';
      api.responder = (_) async => {'token': 'novo'};
      final tokens = FakeTokenStorage('velho');
      await AuthRepository(api, tokens).changePassword('atual', 'nova12345');
      expect(api.requests.single.path, '/auth/change-password');
      expect(api.requests.single.data, {
        'currentPassword': 'atual',
        'newPassword': 'nova12345',
      });
      expect(api.currentToken, 'novo');
      expect(tokens.token, 'novo');
    });

    test('changeEmail envia a password e o email', () async {
      final api = FakeApiClient();
      await AuthRepository(
        api,
        FakeTokenStorage(),
      ).changeEmail('atual', 'a@b.pt');
      expect(api.requests.single.path, '/auth/change-email');
      expect(api.requests.single.data, {
        'currentPassword': 'atual',
        'email': 'a@b.pt',
      });
    });
  });

  group('ecrã "A minha conta"', () {
    late List<(String, String)> calls;
    late Future<void> Function(String, String) action;

    setUp(() {
      calls = [];
      action = (a, b) async => calls.add((a, b));
    });

    Future<void> pump(WidgetTester tester, {bool withChanges = true}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: AccountScreen(
            user: ana,
            onDeleteAccount: (_) async {},
            onChangePassword: withChanges ? (a, b) => action(a, b) : null,
            onChangeEmail: withChanges ? (a, b) => action(a, b) : null,
          ),
        ),
      );
    }

    Finder field(String label) => find.widgetWithText(TextFormField, label);

    testWidgets('sem callbacks não mostra as opções', (tester) async {
      await pump(tester, withChanges: false);
      expect(find.text('Mudar password'), findsNothing);
      expect(find.text('Mudar email'), findsNothing);
    });

    testWidgets('mudar password: valida, envia e avisa', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Mudar password'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(find.text('Obrigatório'), findsOneWidget);
      expect(calls, isEmpty);

      await tester.enterText(field('Password atual'), 'velha');
      await tester.enterText(field('Nova password'), 'nova12345');
      await tester.enterText(field('Repetir nova password'), 'nova12346');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(find.text('As passwords não coincidem'), findsOneWidget);

      await tester.enterText(field('Repetir nova password'), 'nova12345');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(calls, [('velha', 'nova12345')]);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.textContaining('Password mudada'), findsOneWidget);
    });

    testWidgets('mudar email: password errada mostra o erro no diálogo', (
      tester,
    ) async {
      action = (_, _) async => throw const ApiException(
        code: 'INVALID_CREDENTIALS',
        message: 'Password errada',
      );
      await pump(tester);
      await tester.tap(find.text('Mudar email'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Password atual'), 'errada');
      await tester.enterText(field('Novo email'), 'sem-arroba');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(find.text('Email inválido'), findsOneWidget);

      await tester.enterText(field('Novo email'), ' ana@novo.pt ');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(find.text('Password errada'), findsOneWidget);
      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('tocar fora do diálogo não o fecha', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Mudar password'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Password atual'), 'velha');
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('mudar email: envia o email sem espaços', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Mudar email'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Password atual'), 'certa');
      await tester.enterText(field('Novo email'), ' ana@novo.pt ');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(calls, [('certa', 'ana@novo.pt')]);
      expect(find.text('Email mudado.'), findsOneWidget);
    });
  });
}
