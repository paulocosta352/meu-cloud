import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/auth/register_screen.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_token_storage.dart';

const _userJson = {'id': 3, 'username': 'rita', 'role': 'user'};

void main() {
  late FakeApiClient api;
  late FakeTokenStorage tokens;
  late List<User?> results;

  setUp(() {
    api = FakeApiClient();
    tokens = FakeTokenStorage();
    results = [];
    api.responder = (_) async => {'token': 'novo', 'user': _userJson};
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              results.add(
                await Navigator.of(context).push<User>(
                  MaterialPageRoute(
                    builder: (_) =>
                        RegisterScreen(auth: AuthRepository(api, tokens)),
                  ),
                ),
              );
            },
            child: const Text('abrir'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  Future<void> fill(
    WidgetTester tester, {
    String confirm = 'segredo123',
  }) async {
    await tester.enterText(field('Código do convite'), ' k7rm-2xqp-9hta ');
    await tester.enterText(field('Utilizador'), ' rita ');
    await tester.enterText(field('Email'), ' rita@exemplo.pt ');
    await tester.enterText(field('Password'), 'segredo123');
    await tester.enterText(field('Repetir password'), confirm);
    await tester.ensureVisible(find.byType(Checkbox));
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
  }

  Future<void> submit(WidgetTester tester) async {
    final button = find.widgetWithText(FilledButton, 'Criar conta');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets('cria a conta, guarda a sessão e devolve o utilizador', (
    tester,
  ) async {
    await pump(tester);
    await fill(tester);
    await submit(tester);
    final r = api.requests.single;
    expect(r.path, '/auth/register');
    expect(r.data, {
      'inviteCode': 'k7rm-2xqp-9hta',
      'username': 'rita',
      'email': 'rita@exemplo.pt',
      'password': 'segredo123',
      'acceptTerms': true,
    });
    expect(tokens.token, 'novo');
    expect(results.single!.username, 'rita');
  });

  testWidgets('sem aceitar os Termos não envia', (tester) async {
    await pump(tester);
    await fill(tester);
    // fill marca a caixa; desmarca-se para ver que é obrigatória.
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await submit(tester);
    expect(find.text('Para continuar tens de aceitar.'), findsOneWidget);
    expect(api.requests, isEmpty);
  });

  testWidgets('valida campos antes de enviar', (tester) async {
    await pump(tester);
    await submit(tester);
    expect(find.text('Obrigatório'), findsNWidgets(2));
    expect(find.text('Email inválido'), findsOneWidget);
    await fill(tester, confirm: 'outra');
    await submit(tester);
    expect(find.text('As passwords não coincidem'), findsOneWidget);
    expect(api.requests, isEmpty);
  });

  testWidgets('convite inválido: mostra o erro e mantém os dados', (
    tester,
  ) async {
    api.responder = (_) async => throw const ApiException(
      code: 'INVITE_INVALID',
      message: 'Convite inválido ou expirado',
    );
    await pump(tester);
    await fill(tester);
    await submit(tester);
    expect(find.text('Convite inválido ou expirado'), findsOneWidget);
    expect(
      tester.widget<TextFormField>(field('Utilizador')).controller!.text,
      ' rita ',
    );
    expect(results, isEmpty);
  });

  testWidgets('voltar com dados escritos pergunta antes de descartar', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(field('Utilizador'), 'rita');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
  });
}
