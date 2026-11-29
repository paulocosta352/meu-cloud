import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/server_backup/server_backup_browse_screen.dart';
import 'package:meu_cloud/features/server_backup/server_backup_repository.dart';
import 'package:meu_cloud/features/server_backup/server_backup_screen.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/server_backup_json.dart';

const _notFound = ApiException(
  code: 'BACKUP_SNAPSHOT_NOT_FOUND',
  message: 'Esse backup não existe',
  statusCode: 404,
);
const _busy = ApiException(
  code: 'BACKUP_BUSY',
  message: 'Já está um backup a decorrer',
  statusCode: 409,
);

void main() {
  late FakeApiClient api;
  final target = ServerBackupTarget.fromJson(backupTargetJson());
  final snapshot = ServerSnapshot.fromJson(snapshotJson());

  /// O conteúdo de cada pasta do backup, por caminho.
  final tree = <String, List<Map<String, dynamic>>>{
    '': [
      backupItemJson('cloud', 'cloud', folder: true, size: 1000),
      backupItemJson('external', 'external', folder: true, size: 500),
      backupItemJson('database', 'database', folder: true, size: 50),
    ],
    'cloud': [
      backupItemJson('users', 'cloud/users', folder: true, size: 800),
      backupItemJson('shared', 'cloud/shared', folder: true, size: 100),
      backupItemJson('system', 'cloud/system', folder: true, size: 100),
    ],
    'cloud/users': [
      backupItemJson('1', 'cloud/users/1', folder: true, size: 800),
    ],
    'cloud/users/1': [
      backupItemJson('fotos', 'cloud/users/1/fotos', folder: true, size: 700),
      backupItemJson('nota.txt', 'cloud/users/1/nota.txt', size: 2048),
    ],
    'external': [
      backupItemJson('Filmes', 'external/2', folder: true, size: 500),
    ],
    'database': [
      backupItemJson('meu-cloud.db', 'database/meu-cloud.db', size: 50),
    ],
  };

  setUp(() {
    api = FakeApiClient();
    api.responder = (r) async {
      if (r.path.endsWith('/browse')) {
        final path = (r.query?['path'] ?? '') as String;
        return {'items': tree[path] ?? <Object>[]};
      }
      if (r.path.endsWith('/snapshots')) {
        return {
          'snapshots': [
            snapshotJson(),
            snapshotJson(
              id: '2025-03-03T03-00-00-000Z',
              createdAt: '2025-03-03T03:00:00.000Z',
              files: 100,
              bytes: 1024,
            ),
          ],
        };
      }
      return {};
    };
  });

  Future<void> pumpBrowse(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        initialRoute: ServerBackupScreen.routeName,
        onGenerateRoute: (settings) => MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => settings.name == ServerBackupScreen.routeName
              ? Scaffold(
                  appBar: AppBar(title: const Text('Ecrã do backup')),
                  body: Builder(
                    builder: (context) => TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ServerBackupBrowseScreen(
                            backup: ServerBackupRepository(api),
                            target: target,
                            snapshot: snapshot,
                          ),
                        ),
                      ),
                      child: const Text('abrir backup'),
                    ),
                  ),
                )
              : const SizedBox(),
        ),
      ),
    );
    await tester.tap(find.text('abrir backup'));
    await tester.pumpAndSettle();
  }

  Future<void> enter(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  List<String> browsedPaths() => [
    for (final r in api.requests.where((r) => r.path.endsWith('/browse')))
      r.query!['path'] as String,
  ];

  group('lista de backups (ServerSnapshotsScreen)', () {
    Future<void> pumpList(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: ServerSnapshotsScreen(
            backup: ServerBackupRepository(api),
            target: target,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('mostra um indicador enquanto carrega', (tester) async {
      final completer = Completer<Map<String, dynamic>>();
      api.responder = (_) => completer.future;
      await tester.pumpWidget(
        MaterialApp(
          home: ServerSnapshotsScreen(
            backup: ServerBackupRepository(api),
            target: target,
          ),
        ),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      completer.complete({'snapshots': <Object>[]});
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('lista os backups, com ficheiros e tamanho', (tester) async {
      await pumpList(tester);
      expect(find.text('Disco USB'), findsOneWidget);
      expect(find.byType(ListTile), findsNWidgets(2));
      expect(find.text('120 ficheiros · 5,0 MB'), findsOneWidget);
      expect(find.text('100 ficheiros · 1,0 KB'), findsOneWidget);
      expect(api.requests.single.path, '/admin/backup/targets/1/snapshots');
    });

    testWidgets('um erro mostra a mensagem', (tester) async {
      api.responder = (_) async => throw _busy;
      await pumpList(tester);
      expect(find.text('Já está um backup a decorrer'), findsOneWidget);
    });

    testWidgets('tocar num backup abre o conteúdo dele', (tester) async {
      await pumpList(tester);
      await tester.tap(find.byType(ListTile).first);
      await tester.pumpAndSettle();
      expect(find.byType(ServerBackupBrowseScreen), findsOneWidget);
      expect(find.text('Pastas dos discos'), findsOneWidget);
    });
  });

  group('explorar um backup', () {
    testWidgets('mostra um indicador enquanto carrega', (tester) async {
      final completer = Completer<Map<String, dynamic>>();
      api.responder = (_) => completer.future;
      await tester.pumpWidget(
        MaterialApp(
          home: ServerBackupBrowseScreen(
            backup: ServerBackupRepository(api),
            target: target,
            snapshot: snapshot,
          ),
        ),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      completer.complete({'items': <Object>[]});
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('o topo mostra nomes em linguagem de gente', (tester) async {
      await pumpBrowse(tester);
      expect(find.text('meu-cloud'), findsOneWidget);
      expect(find.text('Pastas dos discos'), findsOneWidget);
      expect(find.text('Base de dados'), findsOneWidget);
      expect(find.text('cloud'), findsNothing);
      expect(find.text('external'), findsNothing);
      expect(
        find.textContaining('só se restaura pela linha de comandos'),
        findsOneWidget,
      );
      expect(browsedPaths(), ['']);
      final req = api.requests.last;
      expect(
        req.path,
        '/admin/backup/targets/1/snapshots/${snapshot.id}/browse',
      );
    });

    testWidgets('mostra o tamanho de cada item', (tester) async {
      await pumpBrowse(tester);
      expect(find.text('1000 B'), findsOneWidget);
      expect(find.text('500 B'), findsOneWidget);
    });

    testWidgets(
      'dentro de cloud: contas, partilhado e sistema com nomes claros',
      (tester) async {
        await pumpBrowse(tester);
        await enter(tester, 'meu-cloud');
        expect(find.text('Contas (por número)'), findsOneWidget);
        expect(find.text('Partilhado'), findsOneWidget);
        expect(find.text('Sistema (versões, cofre, …)'), findsOneWidget);
        expect(browsedPaths(), ['', 'cloud']);
        // a ajuda só aparece no topo
        expect(find.textContaining('linha de comandos'), findsNothing);
      },
    );

    testWidgets('navega pasta a pasta e o título é o nome da pasta', (
      tester,
    ) async {
      await pumpBrowse(tester);
      await enter(tester, 'meu-cloud');
      await enter(tester, 'Contas (por número)');
      expect(browsedPaths(), ['', 'cloud', 'cloud/users']);
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Contas (por número)'),
        ),
        findsOneWidget,
      );
      await enter(tester, '1');
      expect(find.text('fotos'), findsOneWidget);
      expect(find.text('nota.txt'), findsOneWidget);
      expect(find.text('2.0 KB'), findsNothing);
      expect(find.text('2,0 KB'), findsOneWidget);
    });

    testWidgets('pastas têm ícone de pasta e ficheiros de ficheiro', (
      tester,
    ) async {
      await pumpBrowse(tester);
      await enter(tester, 'meu-cloud');
      await enter(tester, 'Contas (por número)');
      await enter(tester, '1');
      expect(find.byIcon(Icons.folder), findsOneWidget);
      expect(find.byIcon(Icons.insert_drive_file_outlined), findsOneWidget);
    });

    testWidgets('tocar num ficheiro não navega', (tester) async {
      await pumpBrowse(tester);
      await enter(tester, 'meu-cloud');
      await enter(tester, 'Contas (por número)');
      await enter(tester, '1');
      final before = browsedPaths().length;
      await enter(tester, 'nota.txt');
      expect(browsedPaths().length, before);
    });

    testWidgets('voltar atrás regressa ao nível anterior', (tester) async {
      await pumpBrowse(tester);
      await enter(tester, 'meu-cloud');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Base de dados'), findsOneWidget);
    });

    testWidgets('no topo de external mostra o nome da pasta do disco', (
      tester,
    ) async {
      await pumpBrowse(tester);
      await enter(tester, 'Pastas dos discos');
      expect(find.text('Filmes'), findsOneWidget);
    });

    testWidgets('um erro ao carregar mostra a mensagem', (tester) async {
      api.responder = (_) async => throw _notFound;
      await tester.pumpWidget(
        MaterialApp(
          home: ServerBackupBrowseScreen(
            backup: ServerBackupRepository(api),
            target: target,
            snapshot: snapshot,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Esse backup não existe'), findsOneWidget);
    });
  });

  group('restaurar', () {
    Finder restoreButtons() => find.byTooltip('Restaurar');

    testWidgets(
      'no topo não há botão, dentro de meu-cloud há e na base de dados não',
      (tester) async {
        await pumpBrowse(tester);
        // topo: meu-cloud e Pastas dos discos sim, Base de dados não
        // ("cloud" e "external" não começam por "cloud/" nem "external/")
        expect(restoreButtons(), findsNothing);
        await enter(tester, 'meu-cloud');
        expect(restoreButtons(), findsNWidgets(3));
        await tester.pageBack();
        await tester.pumpAndSettle();
        await enter(tester, 'Base de dados');
        expect(restoreButtons(), findsNothing);
      },
    );

    testWidgets('pede confirmação com o nome e só restaura depois', (
      tester,
    ) async {
      await pumpBrowse(tester);
      await enter(tester, 'meu-cloud');
      await tester.tap(restoreButtons().first);
      await tester.pumpAndSettle();
      expect(find.text('Restaurar "Contas (por número)"?'), findsOneWidget);
      expect(
        find.textContaining('Nada é apagado nem substituído'),
        findsOneWidget,
      );
      expect(api.requests.where((r) => r.method == 'POST'), isEmpty);
    });

    testWidgets('cancelar não faz pedido', (tester) async {
      await pumpBrowse(tester);
      await enter(tester, 'meu-cloud');
      await tester.tap(restoreButtons().first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(api.requests.where((r) => r.method == 'POST'), isEmpty);
      expect(find.byType(ServerBackupBrowseScreen), findsOneWidget);
    });

    testWidgets(
      'confirmar faz POST com o caminho, avisa e volta ao ecrã do backup',
      (tester) async {
        await pumpBrowse(tester);
        await enter(tester, 'meu-cloud');
        await tester.tap(restoreButtons().first);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Restaurar'));
        await tester.pumpAndSettle();
        final post = api.requests.singleWhere((r) => r.method == 'POST');
        expect(
          post.path,
          '/admin/backup/targets/1/snapshots/${snapshot.id}/restore',
        );
        expect(post.data, {'path': 'cloud/users'});
        expect(find.text('Restauro a decorrer…'), findsOneWidget);
        expect(find.byType(ServerBackupBrowseScreen), findsNothing);
        expect(find.text('Ecrã do backup'), findsOneWidget);
      },
    );

    testWidgets('restaurar um ficheiro envia o caminho completo dele', (
      tester,
    ) async {
      await pumpBrowse(tester);
      await enter(tester, 'meu-cloud');
      await enter(tester, 'Contas (por número)');
      await enter(tester, '1');
      final row = find.ancestor(
        of: find.text('nota.txt'),
        matching: find.byType(ListTile),
      );
      await tester.tap(
        find.descendant(of: row, matching: find.byTooltip('Restaurar')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Restaurar'));
      await tester.pumpAndSettle();
      expect(api.requests.singleWhere((r) => r.method == 'POST').data, {
        'path': 'cloud/users/1/nota.txt',
      });
    });

    testWidgets('um erro (BACKUP_BUSY) aparece numa mensagem e fica no ecrã', (
      tester,
    ) async {
      await pumpBrowse(tester);
      await enter(tester, 'meu-cloud');
      final before = api.responder;
      api.responder = (r) async {
        if (r.method == 'POST') throw _busy;
        return before(r);
      };
      await tester.tap(restoreButtons().first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Restaurar'));
      await tester.pumpAndSettle();
      expect(find.text('Já está um backup a decorrer'), findsOneWidget);
      expect(find.byType(ServerBackupBrowseScreen), findsOneWidget);
    });
  });
}
