import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/core/api/server_settings.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/auth/login_screen.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_server_storage.dart';
import '../../helpers/fake_token_storage.dart';

const _userJson = {'id': 1, 'username': 'paulo', 'role': 'user'};

void main() {
  late FakeApiClient api;
  late AuthRepository auth;
  late List<User> loggedIn;

  setUp(() {
    api = FakeApiClient();
    auth = AuthRepository(api, FakeTokenStorage());
    loggedIn = [];
  });

  Future<void> pumpLogin(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      home: LoginScreen(auth: auth, onLoggedIn: loggedIn.add),
    ),
  );

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  testWidgets('mostra "Obrigatório" nos dois campos vazios e não faz pedido', (
    tester,
  ) async {
    await pumpLogin(tester);
    await tester.tap(find.text('Entrar'));
    await tester.pump();
    expect(find.text('Obrigatório'), findsNWidgets(2));
    expect(api.requests, isEmpty);
  });

  testWidgets('utilizador só com espaços é considerado vazio', (tester) async {
    await pumpLogin(tester);
    await tester.enterText(field('Utilizador'), '   ');
    await tester.enterText(field('Password'), 'x');
    await tester.tap(find.text('Entrar'));
    await tester.pump();
    expect(find.text('Obrigatório'), findsOneWidget);
    expect(api.requests, isEmpty);
  });

  testWidgets(
    'login com sucesso envia dados (username sem espaços) e chama onLoggedIn',
    (tester) async {
      api.responder = (_) async => {'token': 't', 'user': _userJson};
      await pumpLogin(tester);
      await tester.enterText(field('Utilizador'), '  paulo ');
      await tester.enterText(field('Password'), ' pw ');
      await tester.tap(find.text('Entrar'));
      await tester.pumpAndSettle();
      expect(api.requests.single.data, {
        'username': 'paulo',
        'password': ' pw ',
      });
      expect(loggedIn.single.username, 'paulo');
    },
  );

  testWidgets('mostra a mensagem de erro da API e não chama onLoggedIn', (
    tester,
  ) async {
    api.responder = (_) async => throw const ApiException(
      code: 'INVALID_CREDENTIALS',
      message: 'Credenciais inválidas',
    );
    await pumpLogin(tester);
    await tester.enterText(field('Utilizador'), 'paulo');
    await tester.enterText(field('Password'), 'errada');
    await tester.tap(find.text('Entrar'));
    await tester.pumpAndSettle();
    expect(find.text('Credenciais inválidas'), findsOneWidget);
    expect(loggedIn, isEmpty);
    // The button is enabled again.
    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(button.onPressed, isNotNull);
  });

  testWidgets('a carregar, o botão fica desativado e mostra progresso', (
    tester,
  ) async {
    final completer = Completer<Map<String, dynamic>>();
    api.responder = (_) => completer.future;
    await pumpLogin(tester);
    await tester.enterText(field('Utilizador'), 'paulo');
    await tester.enterText(field('Password'), 'pw');
    await tester.tap(find.text('Entrar'));
    await tester.pump();

    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(button.onPressed, isNull);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Entrar'), findsNothing);

    completer.complete({'token': 't', 'user': _userJson});
    await tester.pumpAndSettle();
    expect(loggedIn, hasLength(1));
  });

  testWidgets('submeter com Enter no campo password faz login', (tester) async {
    api.responder = (_) async => {'token': 't', 'user': _userJson};
    await pumpLogin(tester);
    await tester.enterText(field('Utilizador'), 'paulo');
    await tester.enterText(field('Password'), 'pw');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(loggedIn, hasLength(1));
  });

  testWidgets('o erro anterior desaparece numa nova tentativa', (tester) async {
    api.responder = (_) async =>
        throw const ApiException(code: 'X', message: 'Falhou');
    await pumpLogin(tester);
    await tester.enterText(field('Utilizador'), 'paulo');
    await tester.enterText(field('Password'), 'pw');
    await tester.tap(find.text('Entrar'));
    await tester.pumpAndSettle();
    expect(find.text('Falhou'), findsOneWidget);

    api.responder = (_) async => {'token': 't', 'user': _userJson};
    await tester.tap(find.text('Entrar'));
    await tester.pumpAndSettle();
    expect(find.text('Falhou'), findsNothing);
  });

  testWidgets('a password começa escondida e o olho alterna a visibilidade', (
    tester,
  ) async {
    await pumpLogin(tester);
    EditableText passwordText() => tester.widget<EditableText>(
      find.descendant(
        of: field('Password'),
        matching: find.byType(EditableText),
      ),
    );
    expect(passwordText().obscureText, isTrue);

    await tester.tap(find.byTooltip('Mostrar password'));
    await tester.pump();
    expect(passwordText().obscureText, isFalse);
    expect(find.byTooltip('Esconder password'), findsOneWidget);

    await tester.tap(find.byTooltip('Esconder password'));
    await tester.pump();
    expect(passwordText().obscureText, isTrue);
    expect(find.byTooltip('Mostrar password'), findsOneWidget);
  });

  testWidgets(
    '"Esqueci-me da password" abre o ecrã de recuperação com o nome',
    (tester) async {
      await pumpLogin(tester);
      await tester.enterText(field('Utilizador'), ' paulo ');
      await tester.tap(find.text('Esqueci-me da password'));
      await tester.pumpAndSettle();
      expect(find.text('Recuperar password'), findsOneWidget);
      final loginField = tester.widget<TextFormField>(
        find.widgetWithText(TextFormField, 'Utilizador ou email'),
      );
      expect(loginField.controller!.text, 'paulo');
    },
  );

  testWidgets('se a recuperação devolver um utilizador, chama onLoggedIn', (
    tester,
  ) async {
    api.responder = (r) async => r.path == '/auth/reset-password'
        ? {'token': 't', 'user': _userJson}
        : <String, dynamic>{};
    await pumpLogin(tester);
    await tester.enterText(field('Utilizador'), 'paulo');
    await tester.tap(find.text('Esqueci-me da password'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enviar código'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Código (6 dígitos)'), '123456');
    await tester.enterText(field('Nova password'), 'password-nova');
    await tester.enterText(field('Repetir nova password'), 'password-nova');
    await tester.tap(find.text('Guardar nova password'));
    await tester.pumpAndSettle();

    expect(loggedIn.single.username, 'paulo');
    expect(find.text('Recuperar password'), findsNothing);
  });

  testWidgets(
    'voltar do ecrã de recuperação sem concluir não chama onLoggedIn',
    (tester) async {
      await pumpLogin(tester);
      await tester.tap(find.text('Esqueci-me da password'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Entrar'), findsOneWidget);
      expect(loggedIn, isEmpty);
    },
  );

  group('campo Servidor', () {
    late FakeServerStorage storage;

    Future<void> pumpWithServer(WidgetTester tester) => tester.pumpWidget(
      MaterialApp(
        home: LoginScreen(
          auth: auth,
          onLoggedIn: loggedIn.add,
          server: ServerSettings(api, storage),
        ),
      ),
    );

    setUp(() => storage = FakeServerStorage());

    testWidgets('não aparece sem ServerSettings (web)', (tester) async {
      await pumpLogin(tester);
      expect(field('Servidor'), findsNothing);
    });

    testWidgets('aparece preenchido com o endereço atual', (tester) async {
      await pumpWithServer(tester);
      expect(find.text('http://fake'), findsOneWidget);
    });

    testWidgets('endereço inválido mostra erro e não faz pedidos', (
      tester,
    ) async {
      await pumpWithServer(tester);
      await tester.enterText(field('Servidor'), 'ftp://x');
      await tester.enterText(field('Utilizador'), 'paulo');
      await tester.enterText(field('Password'), 'pw');
      await tester.tap(find.text('Entrar'));
      await tester.pump();
      expect(find.text('Endereço inválido'), findsOneWidget);
      expect(api.requests, isEmpty);
    });

    testWidgets('novo endereço: testa /health, guarda e faz login', (
      tester,
    ) async {
      api.responder = (r) async =>
          r.path == '/auth/login' ? {'token': 't', 'user': _userJson} : {};
      await pumpWithServer(tester);
      await tester.enterText(field('Servidor'), 'novo:3000');
      await tester.enterText(field('Utilizador'), 'paulo');
      await tester.enterText(field('Password'), 'pw');
      await tester.tap(find.text('Entrar'));
      await tester.pumpAndSettle();
      expect(api.requests.map((r) => r.path), ['/health', '/auth/login']);
      expect(storage.url, 'http://novo:3000');
      expect(loggedIn, hasLength(1));
    });

    testWidgets('servidor inacessível: mostra erro e não tenta login', (
      tester,
    ) async {
      api.responder = (_) async => throw ApiException.network();
      await pumpWithServer(tester);
      await tester.enterText(field('Servidor'), 'errado:3000');
      await tester.enterText(field('Utilizador'), 'paulo');
      await tester.enterText(field('Password'), 'pw');
      await tester.tap(find.text('Entrar'));
      await tester.pumpAndSettle();
      expect(find.text('Não foi possível ligar ao servidor'), findsOneWidget);
      expect(api.requests.map((r) => r.path), ['/health']);
      expect(loggedIn, isEmpty);
    });
  });

  testWidgets(
    'erro ao guardar a sessão aparece no ecrã (não falha em silêncio)',
    (tester) async {
      api.responder = (_) async => {'token': 't', 'user': _userJson};
      auth = AuthRepository(api, _FailingTokenStorage());
      await pumpLogin(tester);
      await tester.enterText(field('Utilizador'), 'paulo');
      await tester.enterText(field('Password'), 'pw');
      await tester.tap(find.text('Entrar'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Não foi possível iniciar sessão'),
        findsOneWidget,
      );
      expect(loggedIn, isEmpty);
    },
  );

  testWidgets('"Tenho um convite" cria a conta e entra na app', (tester) async {
    api.responder = (r) async => r.path == '/auth/register'
        ? {'token': 't', 'user': _userJson}
        : <String, dynamic>{};
    await pumpLogin(tester);
    await tester.tap(find.text('Tenho um convite'));
    await tester.pumpAndSettle();
    expect(find.text('Código do convite'), findsOneWidget);
    await tester.enterText(field('Código do convite'), 'K7RM-2XQP-9HTA');
    await tester.enterText(field('Utilizador'), 'paulo');
    await tester.enterText(field('Email'), 'p@exemplo.pt');
    await tester.enterText(field('Password'), 'segredo123');
    await tester.enterText(field('Repetir password'), 'segredo123');
    await tester.ensureVisible(find.byType(Checkbox));
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Criar conta'));
    await tester.pumpAndSettle();
    expect(loggedIn.single.username, 'paulo');
  });
}

/// Simulates a browser without WebCrypto: saving the token fails.
class _FailingTokenStorage extends FakeTokenStorage {
  @override
  Future<void> save(String token) async => throw StateError('sem WebCrypto');
}
