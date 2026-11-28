import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/platform/local_files.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/features/files/files_screen.dart';
import 'package:meu_cloud/features/shares/shares_repository.dart';
import 'package:meu_cloud/features/versions/versions_screen.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_browser_files.dart';
import '../../helpers/fake_file_picker.dart';

Map<String, dynamic> _file(String name) => {
  'name': name,
  'path': name,
  'type': 'file',
  'size': 3,
  'modifiedAt': '2026-01-01T00:00:00Z',
};

Map<String, dynamic> _folder(String name) => {
  'name': name,
  'path': name,
  'type': 'folder',
  'itemCount': 0,
  'modifiedAt': '2026-01-01T00:00:00Z',
};

/// "Substituir" ficheiros que já existem e o menu "Versões" no explorador.
void main() {
  late FakeApiClient api;
  late FakeBrowserFiles browser;
  late FakeFilePicker picker;
  final originalPicker = FilePickerPlatform.instance;
  var entries = <Map<String, dynamic>>[];
  var diskEdit = true;
  var shareEdit = false;

  setUp(() {
    api = FakeApiClient();
    browser = FakeBrowserFiles();
    picker = FakeFilePicker();
    FilePickerPlatform.instance = picker;
    entries = [_file('a.txt'), _file('b.txt'), _folder('docs')];
    diskEdit = true;
    shareEdit = false;
    api.responder = (r) async {
      if (r.path == '/shares/incoming') {
        return {
          'shares': [
            {
              'id': 7,
              'name': 'Família',
              'owner': 'ana',
              'user': 'rui',
              'canEdit': shareEdit,
              'createdAt': '2026-11-26T10:00:00.000Z',
            },
          ],
          'disks': [
            {
              'id': 3,
              'name': 'Fotos antigas',
              'canEdit': diskEdit,
              'available': true,
            },
          ],
        };
      }
      if (r.method == 'GET' && r.path == '/files') return {'entries': entries};
      if (r.method == 'GET' && r.path == '/versions') {
        return {
          'versions': [
            {
              'id': 5,
              'size': 3,
              'modifiedAt': '2026-03-01T10:00:00.000Z',
              'createdAt': '2026-03-05T12:00:00.000Z',
            },
          ],
        };
      }
      if (r.method == 'POST' && r.path == '/uploads') {
        return {
          'id': 'u-${(r.data! as Map)['name']}',
          'offset': 0,
          'chunkSize': 1 << 20,
        };
      }
      if (r.method == 'PATCH') {
        return {'offset': r.query!['length'], 'done': true};
      }
      return {};
    };
  });
  tearDown(() => FilePickerPlatform.instance = originalPicker);

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: FilesScreen(
          files: FilesRepository(api),
          user: const User(id: 1, username: 'paulo', role: 'user'),
          onLogout: () {},
          browserFiles: browser,
          shares: SharesRepository(api),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<Map<dynamic, dynamic>> uploadsCreated() => [
    for (final r in api.requests)
      if (r.method == 'POST' && r.path == '/uploads') r.data! as Map,
  ];

  Future<void> sendFiles(WidgetTester tester, List<LocalFile> files) async {
    browser.nextFiles = FolderPick(files: files);
    await tester.tap(find.text('Enviar'));
    await tester.pumpAndSettle();
  }

  group('enviar ficheiros com nomes que já existem', () {
    testWidgets('pergunta e mostra quais são os repetidos', (tester) async {
      await pump(tester);
      await sendFiles(tester, [
        memFile('a.txt', 'x'),
        memFile('novo.txt', 'y'),
      ]);
      expect(find.text('Já existem ficheiros com estes nomes'), findsOneWidget);
      expect(
        find.text('1 ficheiro(s) já existe(m) aqui: a.txt'),
        findsOneWidget,
      );
      expect(uploadsCreated(), isEmpty);
    });

    testWidgets('Cancelar não envia nada', (tester) async {
      await pump(tester);
      await sendFiles(tester, [
        memFile('a.txt', 'x'),
        memFile('novo.txt', 'y'),
      ]);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(uploadsCreated(), isEmpty);
      expect(find.text('Já existem ficheiros com estes nomes'), findsNothing);
    });

    testWidgets('"Manter os dois" envia tudo sem replace', (tester) async {
      await pump(tester);
      await sendFiles(tester, [
        memFile('a.txt', 'x'),
        memFile('novo.txt', 'y'),
      ]);
      await tester.tap(find.text('Manter os dois'));
      await tester.pumpAndSettle();
      expect(uploadsCreated(), [
        {'path': '', 'name': 'a.txt', 'size': 1},
        {'path': '', 'name': 'novo.txt', 'size': 1},
      ]);
    });

    testWidgets('"Substituir" envia com replace só os repetidos', (
      tester,
    ) async {
      await pump(tester);
      await sendFiles(tester, [
        memFile('a.txt', 'x'),
        memFile('novo.txt', 'y'),
        memFile('b.txt', 'zz'),
      ]);
      expect(
        find.text('2 ficheiro(s) já existe(m) aqui: a.txt, b.txt'),
        findsOneWidget,
      );
      await tester.tap(find.text('Substituir (guarda a versão anterior)'));
      await tester.pumpAndSettle();
      expect(uploadsCreated(), [
        {'path': '', 'name': 'a.txt', 'size': 1, 'replace': true},
        {'path': '', 'name': 'novo.txt', 'size': 1},
        {'path': '', 'name': 'b.txt', 'size': 2, 'replace': true},
      ]);
    });

    testWidgets('sem nomes repetidos não pergunta e envia logo', (
      tester,
    ) async {
      await pump(tester);
      await sendFiles(tester, [memFile('novo.txt', 'y')]);
      expect(find.text('Já existem ficheiros com estes nomes'), findsNothing);
      expect(uploadsCreated(), [
        {'path': '', 'name': 'novo.txt', 'size': 1},
      ]);
    });

    testWidgets('uma pasta com o mesmo nome não conta como repetida', (
      tester,
    ) async {
      await pump(tester);
      await sendFiles(tester, [memFile('docs', 'y')]);
      expect(find.text('Já existem ficheiros com estes nomes'), findsNothing);
      expect(uploadsCreated(), hasLength(1));
    });

    testWidgets('ficheiros dentro de subpastas enviadas não perguntam', (
      tester,
    ) async {
      await pump(tester);
      await sendFiles(tester, [memFile('Fotos/a.txt', 'y')]);
      expect(find.text('Já existem ficheiros com estes nomes'), findsNothing);
      expect(uploadsCreated(), [
        {'path': 'Fotos', 'name': 'a.txt', 'size': 1},
      ]);
    });

    testWidgets('numa pasta de disco não pergunta e não manda replace', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.text('Comigo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fotos antigas'));
      await tester.pumpAndSettle();
      await sendFiles(tester, [memFile('a.txt', 'x')]);
      expect(find.text('Já existem ficheiros com estes nomes'), findsNothing);
      final created = uploadsCreated();
      expect(created, hasLength(1));
      expect(created.single.containsKey('replace'), isFalse);
    });
  });

  group('menu "Versões"', () {
    Future<void> openMenu(WidgetTester tester, String name) async {
      await tester.longPress(find.text(name));
      await tester.pumpAndSettle();
    }

    testWidgets('aparece nos ficheiros', (tester) async {
      await pump(tester);
      await openMenu(tester, 'a.txt');
      expect(find.text('Versões'), findsOneWidget);
    });

    testWidgets('não aparece nas pastas', (tester) async {
      await pump(tester);
      await openMenu(tester, 'docs');
      expect(find.text('Apagar "docs"'), findsOneWidget);
      expect(find.text('Versões'), findsNothing);
    });

    testWidgets('não aparece nas pastas de disco', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Comigo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fotos antigas'));
      await tester.pumpAndSettle();
      await openMenu(tester, 'a.txt');
      expect(find.text('Apagar "a.txt"'), findsOneWidget);
      expect(find.text('Versões'), findsNothing);
    });

    testWidgets('abre o ecrã das versões do ficheiro', (tester) async {
      await pump(tester);
      await openMenu(tester, 'a.txt');
      await tester.tap(find.text('Versões'));
      await tester.pumpAndSettle();
      expect(find.byType(VersionsScreen), findsOneWidget);
      expect(find.text('Versões de "a.txt"'), findsOneWidget);
      final r = api.requests.lastWhere((r) => r.path == '/versions');
      expect(r.query, {'space': 'personal', 'path': 'a.txt'});
      expect(find.text('Restaurar'), findsOneWidget);
    });

    testWidgets('numa pasta partilhada só para ver não há Restaurar', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.text('Comigo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Família'));
      await tester.pumpAndSettle();
      await openMenu(tester, 'a.txt');
      await tester.tap(find.text('Versões'));
      await tester.pumpAndSettle();
      expect(find.byType(VersionsScreen), findsOneWidget);
      expect(
        api.requests.lastWhere((r) => r.path == '/versions').query?['share'],
        '7',
      );
      expect(find.text('Restaurar'), findsNothing);
    });

    testWidgets('numa pasta partilhada com "pode editar" há Restaurar', (
      tester,
    ) async {
      shareEdit = true;
      await pump(tester);
      await tester.tap(find.text('Comigo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Família'));
      await tester.pumpAndSettle();
      await openMenu(tester, 'a.txt');
      await tester.tap(find.text('Versões'));
      await tester.pumpAndSettle();
      expect(find.text('Restaurar'), findsOneWidget);
    });

    testWidgets('depois de restaurar, a lista de ficheiros é recarregada', (
      tester,
    ) async {
      await pump(tester);
      await openMenu(tester, 'a.txt');
      await tester.tap(find.text('Versões'));
      await tester.pumpAndSettle();
      final before = api.requests.where((r) => r.path == '/files').length;
      await tester.tap(find.text('Restaurar'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Restaurar'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(VersionsScreen), findsNothing);
      expect(
        api.requests.where((r) => r.path == '/files').length,
        greaterThan(before),
      );
    });

    testWidgets('voltar sem restaurar não recarrega a lista', (tester) async {
      await pump(tester);
      await openMenu(tester, 'a.txt');
      await tester.tap(find.text('Versões'));
      await tester.pumpAndSettle();
      final before = api.requests.where((r) => r.path == '/files').length;
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(api.requests.where((r) => r.path == '/files').length, before);
    });
  });
}
