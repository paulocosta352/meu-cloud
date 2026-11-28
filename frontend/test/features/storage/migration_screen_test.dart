import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/setup/setup_screen.dart';
import 'package:meu_cloud/features/storage/migration_screen.dart';
import 'package:meu_cloud/features/storage/storage_repository.dart';
import 'package:meu_cloud/features/storage/storage_screen.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/storage_json.dart';

Map<String, dynamic> _disk(
  String mount, {
  bool recommended = false,
  bool isSystem = false,
}) => {
  'mount': mount,
  'suggestedPath': '$mount/MeuCloud',
  'totalBytes': 1000000,
  'freeBytes': 500000,
  'isSystem': isSystem,
  'isNetwork': false,
  'recommended': recommended,
};

void main() {
  late FakeApiClient api;
  late Map<String, dynamic> migration;
  late bool fixedByEnv;
  late List<Map<String, dynamic>> disks;
  late ApiException? startError;

  setUp(() {
    api = FakeApiClient();
    migration = {'state': 'idle'};
    fixedByEnv = false;
    startError = null;
    disks = [
      _disk('/', isSystem: true),
      _disk('/mnt/atual'),
      _disk('/mnt/dados', recommended: true),
      _disk('/mnt/outro'),
    ];
    api.responder = (r) async {
      switch ('${r.method} ${r.path}') {
        case 'GET /admin/storage/disks':
          return {
            'current': '/mnt/atual/MeuCloud',
            'fixedByEnv': fixedByEnv,
            'disks': disks,
          };
        case 'GET /admin/storage/migration':
          return migration;
        case 'POST /admin/storage/migration':
          if (startError != null) throw startError!;
          migration = {
            'state': 'copying',
            'totalBytes': 2048,
            'copiedBytes': 512,
            'totalFiles': 4,
            'copiedFiles': 1,
            'current': 'users/1/foto.jpg',
          };
          return migration;
        case 'DELETE /admin/storage/migration':
          migration = {'state': 'idle'};
          return {};
        case 'POST /admin/storage/migration/dismiss':
          migration = {'state': 'idle'};
          return {};
      }
      return {};
    };
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: MigrationScreen(
          storage: StorageRepository(api),
          pollEvery: const Duration(milliseconds: 10),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> confirmStart(WidgetTester tester) async {
    await tester.tap(find.text('Mudar para este disco'));
    await tester.pumpAndSettle();
    expect(find.text('Mudar a cloud de disco?'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Mudar para este disco'),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  /// Deixa passar o tempo do temporizador de consultas.
  Future<void> tick(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump();
  }

  bool requested(String method, String path) =>
      api.requests.any((r) => r.method == method && r.path == path);

  group('escolher o disco', () {
    testWidgets('mostra um indicador enquanto carrega', (tester) async {
      await tester.pumpWidget(
        MaterialApp(home: MigrationScreen(storage: StorageRepository(api))),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('lista os discos sem o atual', (tester) async {
      await pumpScreen(tester);
      expect(find.text('A cloud está em /mnt/atual/MeuCloud'), findsOneWidget);
      expect(find.byType(DiskTile), findsNWidgets(3));
      expect(find.text('/mnt/atual'), findsNothing);
      expect(find.text('/mnt/dados'), findsOneWidget);
      expect(find.text('/mnt/outro'), findsOneWidget);
    });

    testWidgets('escolhe o disco recomendado', (tester) async {
      await pumpScreen(tester);
      expect(
        find.text('Os ficheiros vão ficar em /mnt/dados/MeuCloud'),
        findsOneWidget,
      );
    });

    testWidgets('sem recomendado escolhe o primeiro disponível', (
      tester,
    ) async {
      disks = [_disk('/mnt/atual'), _disk('/mnt/b'), _disk('/mnt/c')];
      await pumpScreen(tester);
      expect(
        find.text('Os ficheiros vão ficar em /mnt/b/MeuCloud'),
        findsOneWidget,
      );
    });

    testWidgets('fixedByEnv mostra a explicação e não deixa escolher', (
      tester,
    ) async {
      fixedByEnv = true;
      await pumpScreen(tester);
      expect(find.textContaining('STORAGE_DIR'), findsOneWidget);
      expect(find.byType(DiskTile), findsNothing);
      expect(find.text('Mudar para este disco'), findsNothing);
    });

    testWidgets('erro a carregar aparece no ecrã', (tester) async {
      api.responder = (_) async => throw const ApiException(
        code: 'FORBIDDEN',
        message: 'Sem permissão',
        statusCode: 403,
      );
      await pumpScreen(tester);
      expect(find.text('Sem permissão'), findsOneWidget);
    });
  });

  group('começar a mudança', () {
    testWidgets('pede confirmação e envia o caminho sugerido', (tester) async {
      await pumpScreen(tester);
      await tester.tap(find.text('Mudar para este disco'));
      await tester.pumpAndSettle();
      expect(find.textContaining('/mnt/dados/MeuCloud'), findsWidgets);
      expect(requested('POST', '/admin/storage/migration'), isFalse);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(requested('POST', '/admin/storage/migration'), isFalse);
      expect(find.text('Mudar a cloud de disco?'), findsNothing);
    });

    testWidgets('confirmar começa e mostra o progresso', (tester) async {
      await pumpScreen(tester);
      await confirmStart(tester);
      final post = api.requests.firstWhere(
        (r) => r.method == 'POST' && r.path == '/admin/storage/migration',
      );
      expect(post.data, {'path': '/mnt/dados/MeuCloud'});
      expect(find.text('A copiar…'), findsOneWidget);
      expect(
        find.text('Até acabar, a cloud está só de leitura.'),
        findsOneWidget,
      );
      expect(find.text('users/1/foto.jpg'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, 0.25);
      expect(find.byType(DiskTile), findsNothing);
      // Deixa o ecrã sem temporizadores pendentes.
      migration = {'state': 'idle'};
      await tick(tester);
    });

    testWidgets('mostra a verificação quando o servidor passa a verifying', (
      tester,
    ) async {
      await pumpScreen(tester);
      await confirmStart(tester);
      migration = {
        'state': 'verifying',
        'totalBytes': 2048,
        'copiedBytes': 2048,
      };
      await tick(tester);
      expect(find.text('A confirmar que nada falta…'), findsOneWidget);
      migration = {'state': 'idle'};
      await tick(tester);
    });

    testWidgets('done mostra a mensagem com a cópia antiga', (tester) async {
      await pumpScreen(tester);
      await confirmStart(tester);
      migration = {
        'state': 'done',
        'previous': {'path': '/mnt/atual/MeuCloud'},
      };
      await tick(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining('Feito'), findsOneWidget);
      expect(
        find.textContaining('A cópia antiga ficou em /mnt/atual/MeuCloud'),
        findsOneWidget,
      );
    });

    testWidgets('OK na mensagem de sucesso chama dismiss', (tester) async {
      migration = {
        'state': 'done',
        'previous': {'path': '/velho'},
      };
      await pumpScreen(tester);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(requested('POST', '/admin/storage/migration/dismiss'), isTrue);
      expect(find.textContaining('Feito'), findsNothing);
    });

    testWidgets('failed mostra o erro e continua a poder escolher', (
      tester,
    ) async {
      await pumpScreen(tester);
      await confirmStart(tester);
      migration = {'state': 'failed', 'error': 'Cópia incompleta: x.txt'};
      await tick(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining('Cópia incompleta: x.txt'), findsOneWidget);
      expect(find.textContaining('A mudança falhou'), findsOneWidget);
      expect(find.text('Mudar para este disco'), findsOneWidget);
    });

    testWidgets('erro do servidor ao começar aparece no ecrã', (tester) async {
      startError = const ApiException(
        code: 'MIGRATION_RUNNING',
        message: 'Já há uma mudança a decorrer',
        statusCode: 409,
      );
      await pumpScreen(tester);
      await confirmStart(tester);
      await tester.pumpAndSettle();
      expect(find.text('Já há uma mudança a decorrer'), findsOneWidget);
      expect(find.text('Mudar para este disco'), findsOneWidget);
    });

    testWidgets('abrir o ecrã com uma cópia a decorrer mostra o progresso', (
      tester,
    ) async {
      migration = {'state': 'copying', 'totalBytes': 100, 'copiedBytes': 10};
      await pumpScreen(tester);
      expect(find.text('A copiar…'), findsOneWidget);
      migration = {'state': 'idle'};
      await tick(tester);
    });
  });

  group('cancelar', () {
    testWidgets('Cancelar durante a cópia faz DELETE e volta à escolha', (
      tester,
    ) async {
      await pumpScreen(tester);
      await confirmStart(tester);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Cancelar'));
      await tester.pump();
      expect(requested('DELETE', '/admin/storage/migration'), isTrue);
      await tick(tester);
      await tester.pumpAndSettle();
      expect(find.text('Mudar para este disco'), findsOneWidget);
    });

    testWidgets('um erro ao cancelar não rebenta o ecrã', (
      tester,
    ) async {
      await pumpScreen(tester);
      await confirmStart(tester);
      final previous = api.responder;
      api.responder = (r) async {
        if (r.method == 'DELETE') {
          throw const ApiException(
            code: 'MIGRATION_NOT_RUNNING',
            message: 'Nada a decorrer',
            statusCode: 409,
          );
        }
        return previous(r);
      };
      await tester.tap(find.widgetWithText(OutlinedButton, 'Cancelar'));
      await tester.pump();
      expect(requested('DELETE', '/admin/storage/migration'), isTrue);
      migration = {'state': 'idle'};
      await tick(tester);
      await tester.pumpAndSettle();
    });
  });

  group('Outra pasta', () {
    testWidgets('vazia dá erro e não envia nada', (tester) async {
      await pumpScreen(tester);
      await tester.tap(find.text('Outra pasta'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mudar para este disco'));
      await tester.pumpAndSettle();
      expect(
        find.text('Escreve a pasta onde guardar os ficheiros'),
        findsOneWidget,
      );
      expect(find.byType(AlertDialog), findsNothing);
      expect(requested('POST', '/admin/storage/migration'), isFalse);
    });

    testWidgets('com texto envia a pasta escrita', (tester) async {
      await pumpScreen(tester);
      await tester.tap(find.text('Outra pasta'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '/srv/cloud');
      await confirmStart(tester);
      final post = api.requests.firstWhere(
        (r) => r.method == 'POST' && r.path == '/admin/storage/migration',
      );
      expect(post.data, {'path': '/srv/cloud'});
      migration = {'state': 'idle'};
      await tick(tester);
    });

    testWidgets('só espaços conta como vazio', (tester) async {
      await pumpScreen(tester);
      await tester.tap(find.text('Outra pasta'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '   ');
      await tester.tap(find.text('Mudar para este disco'));
      await tester.pumpAndSettle();
      expect(
        find.text('Escreve a pasta onde guardar os ficheiros'),
        findsOneWidget,
      );
    });
  });

  group('StorageScreen: botão Mudar de disco', () {
    Future<void> pumpStorage(WidgetTester tester, {required bool admin}) async {
      final previous = api.responder;
      api.responder = (r) async =>
          r.path == '/storage' ? storageJson(admin: admin) : previous(r);
      await tester.pumpWidget(
        MaterialApp(
          home: StorageScreen(storage: StorageRepository(api), isAdmin: admin),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('admin vê o botão e abre o ecrã', (tester) async {
      await pumpStorage(tester, admin: true);
      expect(find.byTooltip('Mudar de disco'), findsOneWidget);
      await tester.tap(find.byTooltip('Mudar de disco'));
      await tester.pumpAndSettle();
      expect(find.byType(MigrationScreen), findsOneWidget);
    });

    testWidgets('utilizador normal não vê o botão', (tester) async {
      await pumpStorage(tester, admin: false);
      expect(find.byTooltip('Mudar de disco'), findsNothing);
      expect(find.byIcon(Icons.drive_file_move_outline), findsNothing);
    });
  });
}
