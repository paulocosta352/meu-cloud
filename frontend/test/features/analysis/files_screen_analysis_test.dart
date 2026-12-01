import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/features/files/files_screen.dart';
import 'package:meu_cloud/features/shares/shares_repository.dart';
import 'package:meu_cloud/features/trash/trash_repository.dart';

import '../../helpers/analysis_json.dart';
import '../../helpers/fake_api_client.dart';
import '../../helpers/home_navigation.dart';

const _wide = Size(1200, 900);
const _narrow = Size(420, 900);

Map<String, dynamic> _folder(String path) => {
  'name': path.split('/').last,
  'path': path,
  'type': 'folder',
  'modifiedAt': '2026-01-01T00:00:00Z',
};

Map<String, dynamic> _share({bool canEdit = false}) => {
  'id': 7,
  'name': 'Família',
  'owner': 'ana',
  'user': 'rui',
  'canEdit': canEdit,
  'createdAt': '2026-11-26T10:00:00.000Z',
};

Map<String, dynamic> _disk({bool canEdit = false}) => {
  'id': 3,
  'name': 'Fotos antigas',
  'canEdit': canEdit,
  'available': true,
};

void main() {
  late FakeApiClient api;
  var shareCanEdit = false;
  var diskCanEdit = false;

  setUp(() {
    api = FakeApiClient();
    shareCanEdit = false;
    diskCanEdit = false;
    api.responder = (r) async {
      if (r.path == '/shares/incoming') {
        return {
          'shares': [_share(canEdit: shareCanEdit)],
          'disks': [_disk(canEdit: diskCanEdit)],
        };
      }
      if (r.path == '/files') {
        return {
          'entries': r.query?['path'] == ''
              ? [_folder('Docs')]
              : <Map<String, dynamic>>[],
        };
      }
      if (r.path == '/analysis') {
        return analysisStatusJson(
          'done',
          result: analysisResultJson(
            duplicates: [
              duplicateGroupJson(10, [
                analyzedFileJson('a.txt', 10),
                analyzedFileJson('b.txt', 10),
              ]),
            ],
          ),
        );
      }
      if (r.path == '/analysis/folders') return {'folders': <dynamic>[]};
      return {};
    };
  });

  Future<void> pump(WidgetTester tester, {required Size size}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: FilesScreen(
          files: FilesRepository(api),
          user: const User(id: 2, username: 'rui', role: 'user'),
          onLogout: () {},
          shares: SharesRepository(api),
          trash: TrashRepository(api),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openComigo(WidgetTester tester) async {
    await tester.tap(find.text('Comigo'));
    await tester.pumpAndSettle();
  }

  Future<void> openMenu(WidgetTester tester) async {
    await tapHomeTab(tester, 'Mais');
    await tester.pumpAndSettle();
  }

  List<RecordedRequest> analysisGets() => api.requests
      .where((r) => r.method == 'GET' && r.path == '/analysis')
      .toList();

  group('ecrã largo (barra lateral, separador Mais)', () {
    testWidgets('no topo do espaço pessoal o ícone existe', (tester) async {
      await pump(tester, size: _wide);
      await tapHomeTab(tester, 'Mais');
      expect(moreItem('Análise de espaço'), findsOneWidget);
      expect(find.byIcon(Icons.donut_small), findsOneWidget);
    });

    testWidgets('tocar abre a análise do espaço atual', (tester) async {
      await pump(tester, size: _wide);
      await openFromMore(tester, 'Análise de espaço');
      await tester.pumpAndSettle();
      expect(find.text('Duplicados'), findsOneWidget);
      expect(analysisGets().single.query, {'space': 'personal'});
    });

    testWidgets('no espaço partilhado pede space=shared', (tester) async {
      await pump(tester, size: _wide);
      await tester.tap(find.text('Partilhado'));
      await tester.pumpAndSettle();
      await openFromMore(tester, 'Análise de espaço');
      await tester.pumpAndSettle();
      expect(analysisGets().single.query, {'space': 'shared'});
    });

    testWidgets('dentro de uma pasta o ícone continua presente', (
      tester,
    ) async {
      await pump(tester, size: _wide);
      await tester.tap(find.text('Docs'));
      await tester.pumpAndSettle();
      await tapHomeTab(tester, 'Mais');
      expect(moreItem('Análise de espaço'), findsOneWidget);
    });

    testWidgets('na lista do separador Comigo o ícone está escondido', (
      tester,
    ) async {
      await pump(tester, size: _wide);
      await openComigo(tester);
      expect(find.text('Família'), findsOneWidget);
      await tapHomeTab(tester, 'Mais');
      expect(moreItem('Análise de espaço'), findsNothing);
    });

    testWidgets('dentro de uma pasta partilhada pede ?share=', (tester) async {
      await pump(tester, size: _wide);
      await openComigo(tester);
      await tester.tap(find.text('Família'));
      await tester.pumpAndSettle();
      await openFromMore(tester, 'Análise de espaço');
      await tester.pumpAndSettle();
      final q = analysisGets().single.query!;
      expect(q['share'], '7');
      expect(q.containsKey('external'), isFalse);
    });

    testWidgets('dentro de uma pasta de disco pede ?external=', (tester) async {
      await pump(tester, size: _wide);
      await openComigo(tester);
      await tester.tap(find.text('Fotos antigas'));
      await tester.pumpAndSettle();
      await openFromMore(tester, 'Análise de espaço');
      await tester.pumpAndSettle();
      final q = analysisGets().single.query!;
      expect(q['external'], '3');
      expect(q.containsKey('share'), isFalse);
    });

    testWidgets('voltar da análise recarrega a lista de ficheiros', (
      tester,
    ) async {
      await pump(tester, size: _wide);
      final before = api.requests.where((r) => r.path == '/files').length;
      await openFromMore(tester, 'Análise de espaço');
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      // Volta-se ao separador "Mais"; a lista de ficheiros já foi pedida de novo.
      await tapHomeTab(tester, 'Ficheiros');
      expect(find.text('Docs'), findsOneWidget);
      expect(
        api.requests.where((r) => r.path == '/files').length,
        greaterThan(before),
      );
    });
  });

  group('permissões herdadas pela análise', () {
    Future<void> openDuplicatesIn(WidgetTester tester, String folder) async {
      await pump(tester, size: _wide);
      await openComigo(tester);
      await tester.tap(find.text(folder));
      await tester.pumpAndSettle();
      await openFromMore(tester, 'Análise de espaço');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(Tab, 'Duplicados'));
      await tester.pumpAndSettle();
    }

    testWidgets('pasta partilhada só de leitura: sem botões de apagar', (
      tester,
    ) async {
      await openDuplicatesIn(tester, 'Família');
      expect(find.text('2 cópias de 10 B'), findsOneWidget);
      expect(find.text('Manter o mais antigo'), findsNothing);
      expect(find.byTooltip('Apagar'), findsNothing);
    });

    testWidgets('pasta partilhada com edição: pode apagar (para o Lixo)', (
      tester,
    ) async {
      shareCanEdit = true;
      await openDuplicatesIn(tester, 'Família');
      await tester.tap(find.text('Manter o mais antigo'));
      await tester.pumpAndSettle();
      expect(
        find.text('Vai para o Lixo, de onde o podes restaurar.'),
        findsOneWidget,
      );
    });

    testWidgets('pasta de disco com edição: o apagar é definitivo', (
      tester,
    ) async {
      diskCanEdit = true;
      await openDuplicatesIn(tester, 'Fotos antigas');
      await tester.tap(find.text('Manter o mais antigo'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('apagar é definitivo, não vai para o Lixo'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Apagar'));
      await tester.pumpAndSettle();
      final trash = api.requests.singleWhere((r) => r.path == '/files/trash');
      expect(trash.query?['external'], '3');
      expect(trash.data, {
        'paths': ['b.txt'],
      });
    });

    testWidgets('pasta de disco só de leitura: sem botões de apagar', (
      tester,
    ) async {
      await openDuplicatesIn(tester, 'Fotos antigas');
      expect(find.byTooltip('Apagar'), findsNothing);
      expect(find.text('Manter o mais antigo'), findsNothing);
    });

    testWidgets('no espaço pessoal pode apagar', (tester) async {
      await pump(tester, size: _wide);
      await openFromMore(tester, 'Análise de espaço');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(Tab, 'Duplicados'));
      await tester.pumpAndSettle();
      expect(find.text('Manter o mais antigo'), findsOneWidget);
    });
  });

  group('ecrã estreito (barra em baixo, separador Mais)', () {
    testWidgets('o menu tem "Análise de espaço" no topo do espaço pessoal', (
      tester,
    ) async {
      await pump(tester, size: _narrow);
      await openMenu(tester);
      expect(find.text('Análise de espaço'), findsOneWidget);
    });

    testWidgets('escolher a opção abre a análise', (tester) async {
      await pump(tester, size: _narrow);
      await openMenu(tester);
      await tester.tap(find.text('Análise de espaço'));
      await tester.pumpAndSettle();
      expect(find.text('Duplicados'), findsOneWidget);
      expect(analysisGets(), hasLength(1));
    });

    testWidgets('dentro de uma pasta a opção existe', (tester) async {
      await pump(tester, size: _narrow);
      await tester.tap(find.text('Docs'));
      await tester.pumpAndSettle();
      await openMenu(tester);
      expect(find.text('Análise de espaço'), findsOneWidget);
    });

    testWidgets('na lista do separador Comigo a opção não aparece', (
      tester,
    ) async {
      await pump(tester, size: _narrow);
      await openComigo(tester);
      await openMenu(tester);
      expect(find.text('Análise de espaço'), findsNothing);
    });

    testWidgets('dentro de uma pasta partilhada a opção aparece', (
      tester,
    ) async {
      await pump(tester, size: _narrow);
      await openComigo(tester);
      await tester.tap(find.text('Família'));
      await tester.pumpAndSettle();
      await openMenu(tester);
      expect(find.text('Análise de espaço'), findsOneWidget);
    });
  });
}
