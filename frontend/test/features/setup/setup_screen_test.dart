import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/setup/setup_repository.dart';
import 'package:meu_cloud/features/setup/setup_screen.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_token_storage.dart';

const _userJson = {'id': 1, 'username': 'ana', 'role': 'admin'};

Map<String, dynamic> _disk(
  String mount, {
  bool recommended = false,
  bool isSystem = false,
  bool isNetwork = false,
}) => {
  'mount': mount,
  'suggestedPath': '$mount/MeuCloud',
  'totalBytes': 1000000,
  'freeBytes': 500000,
  'isSystem': isSystem,
  'isNetwork': isNetwork,
  'recommended': recommended,
};

ApiException _error(String code, String message) =>
    ApiException(code: code, message: message, statusCode: 400);

void main() {
  late FakeApiClient api;
  late List<User?> done;
  late List<Map<String, dynamic>> disks;
  late bool storageNeedsAdmin;

  setUp(() {
    api = FakeApiClient();
    done = [];
    disks = [
      _disk('/', isSystem: true),
      _disk('/mnt/dados', recommended: true),
      _disk('/mnt/nas', isNetwork: true),
    ];
    storageNeedsAdmin = true;
    api.responder = (r) async {
      switch (r.path) {
        case '/setup/verify':
          if ((r.data as Map)['code'] != 'ABCD-2345') {
            throw _error('SETUP_CODE_INVALID', 'Código errado');
          }
          return {};
        case '/setup/disks':
          return {'disks': disks};
        case '/setup/storage':
          return {
            'path': '/x',
            'existing': !storageNeedsAdmin,
            'needsAdmin': storageNeedsAdmin,
          };
        case '/setup/admin':
          return {'token': 'tk', 'user': _userJson};
        case '/setup/status':
          return {'setup': false};
      }
      return {};
    };
  });

  Future<void> pumpScreen(
    WidgetTester tester, {
    bool needsStorage = true,
  }) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: SetupScreen(
          setup: SetupRepository(api),
          auth: AuthRepository(api, FakeTokenStorage()),
          status: SetupStatus(needsStorage: needsStorage, needsAdmin: true),
          onDone: done.add,
          waitForServer: Duration.zero,
        ),
      ),
    );
  }

  Future<void> enterCode(WidgetTester tester, String code) async {
    await tester.enterText(find.byType(TextField), code);
    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  Future<void> fillAdmin(
    WidgetTester tester, {
    String username = 'ana',
    String email = '',
    String password = 'segredo123',
    String? confirm,
  }) async {
    await tester.enterText(field('Utilizador'), username);
    await tester.enterText(field('Email (opcional)'), email);
    await tester.enterText(field('Password'), password);
    await tester.enterText(field('Repetir nova password'), confirm ?? password);
    await tester.ensureVisible(find.byType(Checkbox));
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
  }

  bool requested(String path) => api.requests.any((r) => r.path == path);

  group('passo do código', () {
    testWidgets('começa no passo 1 de 3', (tester) async {
      await pumpScreen(tester);
      expect(find.text('Passo 1 de 3'), findsOneWidget);
      expect(find.text('Bem-vindo!'), findsOneWidget);
    });

    testWidgets('explica onde encontrar o código em cada sistema', (
      tester,
    ) async {
      await pumpScreen(tester);
      final text = tester
          .widget<Text>(find.textContaining('Este servidor ainda não'))
          .data!;
      expect(text, contains('setup-code.txt'));
      expect(text, contains('só administradores'));
      expect(text, contains(r'Windows C:\ProgramData\MeuCloud\config'));
      expect(text, contains('Linux: sudo cat /etc/meu-cloud/setup-code.txt'));
      expect(
        text,
        contains(
          'macOS: sudo cat "/Library/Application Support/MeuCloud/setup-code.txt"',
        ),
      );
    });

    testWidgets('código errado mostra o erro e fica no mesmo passo', (
      tester,
    ) async {
      await pumpScreen(tester);
      await enterCode(tester, 'ZZZZ-9999');
      expect(find.text('Código errado'), findsOneWidget);
      expect(find.text('Bem-vindo!'), findsOneWidget);
      expect(requested('/setup/disks'), isFalse);
    });

    testWidgets('código certo mostra os discos', (tester) async {
      await pumpScreen(tester);
      await enterCode(tester, 'ABCD-2345');
      expect(find.text('Passo 2 de 3'), findsOneWidget);
      expect(find.text('Onde guardo os ficheiros?'), findsOneWidget);
      expect(find.text('/mnt/dados'), findsOneWidget);
      expect(find.text('/mnt/nas'), findsOneWidget);
    });

    testWidgets('o erro desaparece ao tentar outra vez com o código certo', (
      tester,
    ) async {
      await pumpScreen(tester);
      await enterCode(tester, 'ZZZZ-9999');
      await enterCode(tester, 'ABCD-2345');
      expect(find.text('Código errado'), findsNothing);
      expect(find.text('Passo 2 de 3'), findsOneWidget);
    });
  });

  group('passo do disco', () {
    testWidgets('o disco recomendado vem escolhido e é o que se envia', (
      tester,
    ) async {
      await pumpScreen(tester);
      await enterCode(tester, 'ABCD-2345');
      expect(find.text('Recomendado'), findsOneWidget);
      expect(
        find.text('Os ficheiros vão ficar em /mnt/dados/MeuCloud'),
        findsOneWidget,
      );
      await tester.tap(find.text('Usar este disco'));
      await tester.pumpAndSettle();
      final req = api.requests.firstWhere((r) => r.path == '/setup/storage');
      expect(req.data, {'path': '/mnt/dados/MeuCloud'});
      expect(req.headers, {'x-setup-code': 'ABCD-2345'});
    });

    testWidgets('escolher o disco do sistema mostra um aviso', (tester) async {
      await pumpScreen(tester);
      await enterCode(tester, 'ABCD-2345');
      expect(find.textContaining('Este é o disco do sistema'), findsNothing);
      await tester.tap(find.text('/'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Este é o disco do sistema'), findsOneWidget);
      expect(find.text('Sistema'), findsOneWidget);
    });

    testWidgets('escolher um disco de rede mostra um aviso', (tester) async {
      await pumpScreen(tester);
      await enterCode(tester, 'ABCD-2345');
      await tester.tap(find.text('/mnt/nas'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Este disco está na rede'), findsOneWidget);
      expect(find.text('Rede'), findsOneWidget);
    });

    testWidgets('"Outra pasta" com caminho vazio dá erro e não faz pedido', (
      tester,
    ) async {
      await pumpScreen(tester);
      await enterCode(tester, 'ABCD-2345');
      await tester.tap(find.text('Outra pasta'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Usar este disco'));
      await tester.pumpAndSettle();
      expect(
        find.text('Escreve a pasta onde guardar os ficheiros'),
        findsOneWidget,
      );
      expect(requested('/setup/storage'), isFalse);
    });

    testWidgets('"Outra pasta" envia o caminho escrito', (tester) async {
      await pumpScreen(tester);
      await enterCode(tester, 'ABCD-2345');
      await tester.tap(find.text('Outra pasta'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Pasta'),
        ' /srv/x ',
      );
      await tester.tap(find.text('Usar este disco'));
      await tester.pumpAndSettle();
      final req = api.requests.firstWhere((r) => r.path == '/setup/storage');
      expect(req.data, {'path': '/srv/x'});
    });

    testWidgets('erro do servidor ao escolher a pasta é mostrado', (
      tester,
    ) async {
      await pumpScreen(tester);
      await enterCode(tester, 'ABCD-2345');
      final ok = api.responder;
      api.responder = (r) async => r.path == '/setup/storage'
          ? throw _error('STORAGE_PATH_INVALID', 'A pasta não está vazia')
          : ok(r);
      await tester.tap(find.text('Usar este disco'));
      await tester.pumpAndSettle();
      expect(find.text('A pasta não está vazia'), findsOneWidget);
      expect(find.text('Onde guardo os ficheiros?'), findsOneWidget);
    });

    testWidgets('sem discos a lista começa em "Outra pasta"', (tester) async {
      disks = [];
      await pumpScreen(tester);
      await enterCode(tester, 'ABCD-2345');
      expect(find.widgetWithText(TextField, 'Pasta'), findsOneWidget);
    });

    testWidgets('sem disco recomendado escolhe o primeiro', (tester) async {
      disks = [_disk('/a'), _disk('/b')];
      await pumpScreen(tester);
      await enterCode(tester, 'ABCD-2345');
      expect(
        find.text('Os ficheiros vão ficar em /a/MeuCloud'),
        findsOneWidget,
      );
    });
  });

  group('passo do administrador', () {
    Future<void> toAdmin(WidgetTester tester) async {
      await pumpScreen(tester);
      await enterCode(tester, 'ABCD-2345');
      await tester.tap(find.text('Usar este disco'));
      await tester.pumpAndSettle();
    }

    testWidgets('mostra o passo 3 de 3 depois de escolher o disco', (
      tester,
    ) async {
      await toAdmin(tester);
      expect(find.text('Passo 3 de 3'), findsOneWidget);
      expect(find.text('A tua conta'), findsOneWidget);
    });

    testWidgets('campos vazios mostram validação e não fazem pedido', (
      tester,
    ) async {
      await toAdmin(tester);
      await tester.tap(find.text('Criar conta e entrar'));
      await tester.pump();
      expect(find.text('Pelo menos 3 caracteres'), findsOneWidget);
      expect(find.text('Pelo menos 8 caracteres'), findsWidgets);
      expect(requested('/setup/admin'), isFalse);
    });

    testWidgets('password curta é recusada', (tester) async {
      await toAdmin(tester);
      await fillAdmin(tester, password: 'curta');
      await tester.tap(find.text('Criar conta e entrar'));
      await tester.pump();
      expect(requested('/setup/admin'), isFalse);
    });

    testWidgets('passwords diferentes mostram erro', (tester) async {
      await toAdmin(tester);
      await fillAdmin(tester, confirm: 'outra-coisa');
      await tester.tap(find.text('Criar conta e entrar'));
      await tester.pump();
      expect(find.text('As passwords não coincidem'), findsOneWidget);
      expect(requested('/setup/admin'), isFalse);
    });

    testWidgets('utilizador curto é recusado', (tester) async {
      await toAdmin(tester);
      await fillAdmin(tester, username: 'ab');
      await tester.tap(find.text('Criar conta e entrar'));
      await tester.pump();
      expect(find.text('Pelo menos 3 caracteres'), findsOneWidget);
      expect(requested('/setup/admin'), isFalse);
    });

    testWidgets('no fim inicia a sessão e chama onDone com o utilizador', (
      tester,
    ) async {
      await toAdmin(tester);
      await fillAdmin(tester, email: 'ana@x.pt');
      await tester.tap(find.text('Criar conta e entrar'));
      await tester.pumpAndSettle();
      final req = api.requests.firstWhere((r) => r.path == '/setup/admin');
      expect(req.data, {
        'username': 'ana',
        'password': 'segredo123',
        'email': 'ana@x.pt',
        'acceptTerms': true,
      });
      expect(done, hasLength(1));
      expect(done.single!.username, 'ana');
      expect(done.single!.isAdmin, isTrue);
      expect(api.currentToken, 'tk');
    });

    testWidgets('email vazio não é enviado', (tester) async {
      await toAdmin(tester);
      await fillAdmin(tester);
      await tester.tap(find.text('Criar conta e entrar'));
      await tester.pumpAndSettle();
      final req = api.requests.firstWhere((r) => r.path == '/setup/admin');
      expect((req.data as Map).containsKey('email'), isFalse);
    });

    testWidgets('erro do servidor é mostrado e onDone não é chamado', (
      tester,
    ) async {
      await toAdmin(tester);
      final ok = api.responder;
      api.responder = (r) async => r.path == '/setup/admin'
          ? throw _error('USERNAME_TAKEN', 'Nome já usado')
          : ok(r);
      await fillAdmin(tester);
      await tester.tap(find.text('Criar conta e entrar'));
      await tester.pumpAndSettle();
      expect(find.text('Nome já usado'), findsOneWidget);
      expect(done, isEmpty);
    });
  });

  group('casos especiais', () {
    testWidgets(
      'reinstalação (cloud existente com contas) chama onDone(null)',
      (tester) async {
        storageNeedsAdmin = false;
        await pumpScreen(tester);
        await enterCode(tester, 'ABCD-2345');
        await tester.tap(find.text('Usar este disco'));
        await tester.pumpAndSettle();
        expect(done, [null]);
        expect(requested('/setup/admin'), isFalse);
      },
    );

    testWidgets('com needsStorage false salta o passo do disco', (
      tester,
    ) async {
      await pumpScreen(tester, needsStorage: false);
      expect(find.text('Passo 1 de 2'), findsOneWidget);
      await enterCode(tester, 'ABCD-2345');
      expect(find.text('A tua conta'), findsOneWidget);
      expect(find.text('Passo 2 de 2'), findsOneWidget);
      expect(requested('/setup/disks'), isFalse);
    });
  });
}
