import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/auth/forgot_password_screen.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_token_storage.dart';

const _userJson = {'id': 1, 'username': 'paulo', 'role': 'user'};

void main() {
  late FakeApiClient api;
  late AuthRepository auth;
  late List<User?> results;

  setUp(() {
    api = FakeApiClient();
    auth = AuthRepository(api, FakeTokenStorage());
    results = [];
    api.responder = (r) async => r.path == '/auth/reset-password'
        ? {'token': 't', 'user': _userJson}
        : <String, dynamic>{'message': 'ok'};
  });

  /// Abre o ecrã por cima de uma página inicial, para se poder ver o resultado do pop.
  Future<void> pumpScreen(
    WidgetTester tester, {
    String initialLogin = '',
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                final user = await Navigator.of(context).push<User>(
                  MaterialPageRoute(
                    builder: (_) => ForgotPasswordScreen(
                      auth: auth,
                      initialLogin: initialLogin,
                    ),
                  ),
                );
                results.add(user);
              },
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  Future<void> sendCode(WidgetTester tester, [String login = 'paulo']) async {
    await tester.enterText(field('Utilizador ou email'), login);
    await tester.tap(find.text('Enviar código'));
    await tester.pumpAndSettle();
  }

  Future<void> fillStep2(
    WidgetTester tester, {
    String code = '123456',
    String password = 'password-nova',
    String? confirm,
  }) async {
    await tester.enterText(field('Código (6 dígitos)'), code);
    await tester.enterText(field('Nova password'), password);
    await tester.enterText(field('Repetir nova password'), confirm ?? password);
  }

  group('passo 1: pedir código', () {
    testWidgets('preenche o campo com o login inicial', (tester) async {
      await pumpScreen(tester, initialLogin: 'paulo');
      final f = tester.widget<TextFormField>(field('Utilizador ou email'));
      expect(f.controller!.text, 'paulo');
    });

    testWidgets('login vazio mostra "Obrigatório" e não faz pedido', (
      tester,
    ) async {
      await pumpScreen(tester);
      await tester.enterText(field('Utilizador ou email'), '   ');
      await tester.tap(find.text('Enviar código'));
      await tester.pump();
      expect(find.text('Obrigatório'), findsOneWidget);
      expect(api.requests, isEmpty);
    });

    testWidgets('envia o login sem espaços e passa ao passo 2', (tester) async {
      await pumpScreen(tester);
      await sendCode(tester, '  paulo@exemplo.pt ');
      final r = api.requests.single;
      expect(r.path, '/auth/forgot-password');
      expect(r.data, {'login': 'paulo@exemplo.pt'});

      expect(find.text('Guardar nova password'), findsOneWidget);
      expect(field('Código (6 dígitos)'), findsOneWidget);
      expect(field('Nova password'), findsOneWidget);
      expect(field('Repetir nova password'), findsOneWidget);
      // O login fica bloqueado no passo 2.
      final f = tester.widget<TextFormField>(field('Utilizador ou email'));
      expect(f.enabled, isFalse);
    });

    testWidgets('a carregar, o botão fica desativado e mostra progresso', (
      tester,
    ) async {
      final completer = Completer<Map<String, dynamic>>();
      api.responder = (_) => completer.future;
      await pumpScreen(tester);
      await tester.enterText(field('Utilizador ou email'), 'paulo');
      await tester.tap(find.text('Enviar código'));
      await tester.pump();
      final button = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(button.onPressed, isNull);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      completer.complete({});
      await tester.pumpAndSettle();
      expect(find.text('Guardar nova password'), findsOneWidget);
    });

    testWidgets('erro da API é mostrado e fica no passo 1', (tester) async {
      api.responder = (_) async => throw const ApiException(
        code: 'RATE_LIMITED',
        message: 'Demasiados pedidos',
      );
      await pumpScreen(tester);
      await sendCode(tester);
      expect(find.text('Demasiados pedidos'), findsOneWidget);
      expect(find.text('Enviar código'), findsOneWidget);
      expect(field('Código (6 dígitos)'), findsNothing);
    });
  });

  group('passo 2: nova password', () {
    testWidgets('código que não tem 6 dígitos é recusado sem pedido', (
      tester,
    ) async {
      await pumpScreen(tester);
      await sendCode(tester);
      await fillStep2(tester, code: '12a45');
      await tester.tap(find.text('Guardar nova password'));
      await tester.pump();
      expect(find.text('O código tem 6 dígitos'), findsOneWidget);
      expect(api.requests, hasLength(1));
    });

    testWidgets('password com menos de 8 caracteres é recusada', (
      tester,
    ) async {
      await pumpScreen(tester);
      await sendCode(tester);
      await fillStep2(tester, password: 'curta12');
      await tester.tap(find.text('Guardar nova password'));
      await tester.pump();
      // O texto de ajuda é o mesmo; o erro substitui-o, por isso procura-se o erro.
      final decorator = tester.widget<InputDecorator>(
        find.descendant(
          of: field('Nova password'),
          matching: find.byType(InputDecorator),
        ),
      );
      expect(decorator.decoration.errorText, 'Pelo menos 8 caracteres');
      expect(api.requests, hasLength(1));
    });

    testWidgets('passwords diferentes são recusadas', (tester) async {
      await pumpScreen(tester);
      await sendCode(tester);
      await fillStep2(tester, confirm: 'outra-password');
      await tester.tap(find.text('Guardar nova password'));
      await tester.pump();
      expect(find.text('As passwords não coincidem'), findsOneWidget);
      expect(api.requests, hasLength(1));
    });

    testWidgets(
      'com tudo certo envia o pedido e fecha devolvendo o utilizador',
      (tester) async {
        await pumpScreen(tester);
        await sendCode(tester, ' paulo ');
        await fillStep2(tester);
        await tester.tap(find.text('Guardar nova password'));
        await tester.pumpAndSettle();

        final r = api.requests.last;
        expect(r.path, '/auth/reset-password');
        expect(r.data, {
          'login': 'paulo',
          'code': '123456',
          'newPassword': 'password-nova',
        });
        expect(find.text('Recuperar password'), findsNothing);
        expect(results.single!.username, 'paulo');
      },
    );

    testWidgets('código inválido mostra o erro da API e não fecha', (
      tester,
    ) async {
      await pumpScreen(tester);
      await sendCode(tester);
      api.responder = (_) async => throw const ApiException(
        code: 'RESET_CODE_INVALID',
        message: 'Código de recuperação inválido ou expirado. Pede um novo.',
      );
      await fillStep2(tester);
      await tester.tap(find.text('Guardar nova password'));
      await tester.pumpAndSettle();
      expect(
        find.text('Código de recuperação inválido ou expirado. Pede um novo.'),
        findsOneWidget,
      );
      expect(find.text('Recuperar password'), findsOneWidget);
      expect(results, isEmpty);
    });

    testWidgets('o olho mostra e esconde as duas passwords', (tester) async {
      await pumpScreen(tester);
      await sendCode(tester);
      bool obscured(String label) => tester
          .widget<EditableText>(
            find.descendant(
              of: field(label),
              matching: find.byType(EditableText),
            ),
          )
          .obscureText;
      expect(obscured('Nova password'), isTrue);
      expect(obscured('Repetir nova password'), isTrue);

      await tester.tap(find.byTooltip('Mostrar password'));
      await tester.pump();
      expect(obscured('Nova password'), isFalse);
      expect(obscured('Repetir nova password'), isFalse);
    });

    testWidgets('"Não recebi" volta a pedir o código com os campos vazios', (
      tester,
    ) async {
      await pumpScreen(tester);
      await sendCode(tester);
      await tester.tap(find.text('Não recebi — enviar outro código'));
      await tester.pumpAndSettle();
      expect(api.requests, hasLength(2));
      expect(api.requests.last.path, '/auth/forgot-password');
      expect(api.requests.last.data, {'login': 'paulo'});
    });

    testWidgets('voltar atrás sem concluir não devolve utilizador', (
      tester,
    ) async {
      await pumpScreen(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(results, [null]);
    });
  });
}
