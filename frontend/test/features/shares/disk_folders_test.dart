import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/files/file_entry.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/features/files/files_screen.dart';
import 'package:meu_cloud/features/shares/shares_repository.dart';
import 'package:meu_cloud/features/trash/trash_repository.dart';

import '../../helpers/fake_api_client.dart';

Map<String, dynamic> diskJson({
  int id = 3,
  String name = 'Fotos antigas',
  bool canEdit = false,
}) => {'id': id, 'name': name, 'canEdit': canEdit, 'available': true};

Map<String, dynamic> shareJson() => {
  'id': 7,
  'name': 'Família',
  'owner': 'ana',
  'user': 'rui',
  'canEdit': false,
  'createdAt': '2026-11-26T10:00:00.000Z',
};

Map<String, dynamic> fileJson(String name) => {
  'name': name,
  'path': name,
  'type': 'file',
  'size': 3,
  'modifiedAt': '2026-01-01T00:00:00Z',
};

void main() {
  late FakeApiClient api;

  setUp(() => api = FakeApiClient());

  group('FolderShare.disk', () {
    test('lê id, nome e permissão e marca como pasta de disco', () {
      final s = FolderShare.disk(diskJson(canEdit: true));
      expect(s.id, 3);
      expect(s.name, 'Fotos antigas');
      expect(s.canEdit, isTrue);
      expect(s.isDisk, isTrue);
      expect(s.owner, '');
    });

    test('as partilhas normais não são de disco', () {
      expect(FolderShare.fromJson(shareJson()).isDisk, isFalse);
    });
  });

  group('SharesRepository.incoming', () {
    test('junta as partilhas de pessoas e as pastas dos discos', () async {
      api.responder = (_) async => {
        'shares': [shareJson()],
        'disks': [diskJson(), diskJson(id: 4, name: 'Música', canEdit: true)],
      };
      final all = await SharesRepository(api).incoming();
      expect(api.requests.single.path, '/shares/incoming');
      expect(all.map((s) => s.name), ['Família', 'Fotos antigas', 'Música']);
      expect(all.map((s) => s.isDisk), [false, true, true]);
      expect(all.last.canEdit, isTrue);
    });

    test('aguenta uma resposta sem "disks" (servidor antigo)', () async {
      api.responder = (_) async => {
        'shares': [shareJson()],
      };
      final all = await SharesRepository(api).incoming();
      expect(all, hasLength(1));
      expect(all.single.isDisk, isFalse);
    });

    test('só discos, sem partilhas de pessoas', () async {
      api.responder = (_) async => {
        'shares': <dynamic>[],
        'disks': [diskJson()],
      };
      final all = await SharesRepository(api).incoming();
      expect(all.single.isDisk, isTrue);
    });

    test('tudo vazio dá lista vazia', () async {
      api.responder = (_) async => {
        'shares': <dynamic>[],
        'disks': <dynamic>[],
      };
      expect(await SharesRepository(api).incoming(), isEmpty);
    });
  });

  group('FilesRepository.forShare com disk', () {
    test('disk: true manda ?external= e não ?share=', () async {
      api.responder = (_) async => {'entries': <dynamic>[]};
      await FilesRepository(api)
          .forShare(3, disk: true)
          .list(Space.personal, '');
      expect(api.requests.single.query, {
        'space': 'personal',
        'external': '3',
        'path': '',
      });
    });

    test('sem disk manda ?share= e não ?external=', () async {
      api.responder = (_) async => {'entries': <dynamic>[]};
      await FilesRepository(api).forShare(3).list(Space.personal, '');
      expect(api.requests.single.query, {
        'space': 'personal',
        'share': '3',
        'path': '',
      });
    });

    test('o repositório base não manda nenhum dos dois', () async {
      api.responder = (_) async => {'entries': <dynamic>[]};
      await FilesRepository(api).list(Space.personal, '');
      expect(api.requests.single.query, {'space': 'personal', 'path': ''});
    });

    test('mantém o external nos outros pedidos (apagar)', () async {
      await FilesRepository(api)
          .forShare(3, disk: true)
          .trashMany(Space.personal, ['a.txt']);
      expect(api.requests.single.query?['external'], '3');
      expect(api.requests.single.query?.containsKey('share'), isFalse);
    });
  });

  group('separador "Comigo" com uma pasta de disco', () {
    var entries = <Map<String, dynamic>>[];

    Future<void> pump(WidgetTester tester, {bool canEdit = true}) async {
      entries = [fileJson('a.txt')];
      api.responder = (r) async {
        if (r.path == '/shares/incoming') {
          return {
            'shares': [shareJson()],
            'disks': [diskJson(canEdit: canEdit)],
          };
        }
        if (r.path == '/files') return {'entries': entries};
        return {};
      };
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
      await tester.tap(find.text('Comigo'));
      await tester.pumpAndSettle();
    }

    testWidgets('mostra "Disco do servidor · ..." sem botão de sair', (
      tester,
    ) async {
      await pump(tester, canEdit: false);
      expect(find.text('Disco do servidor · só ver'), findsOneWidget);
      // A partilha de uma pessoa continua com o seu botão.
      expect(find.text('De ana · só ver'), findsOneWidget);
      expect(find.byTooltip('Sair da pasta'), findsOneWidget);
      expect(find.byIcon(Icons.storage), findsOneWidget);
    });

    testWidgets('com permissão de editar o subtítulo diz "pode editar"', (
      tester,
    ) async {
      await pump(tester);
      expect(find.text('Disco do servidor · pode editar'), findsOneWidget);
    });

    testWidgets('só discos: nenhum botão "Sair da pasta"', (tester) async {
      await pump(tester);
      api.responder = (r) async => r.path == '/shares/incoming'
          ? {
              'shares': <dynamic>[],
              'disks': [diskJson()],
            }
          : {'entries': <dynamic>[]};
      await tester.tap(find.text('Pessoal'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Comigo'));
      await tester.pumpAndSettle();
      expect(find.text('Fotos antigas'), findsOneWidget);
      expect(find.byTooltip('Sair da pasta'), findsNothing);
    });

    testWidgets('abrir a pasta de disco pede ?external= aos ficheiros', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.text('Fotos antigas'));
      await tester.pumpAndSettle();
      final list = api.requests.lastWhere((r) => r.path == '/files');
      expect(list.query?['external'], '3');
      expect(list.query?.containsKey('share'), isFalse);
      expect(find.text('a.txt'), findsOneWidget);
    });

    Future<void> openDeleteDialog(WidgetTester tester) async {
      await pump(tester);
      await tester.tap(find.text('Fotos antigas'));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('a.txt'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apagar "a.txt"'));
      await tester.pumpAndSettle();
    }

    testWidgets('ao apagar, o diálogo avisa que é definitivo', (tester) async {
      await openDeleteDialog(tester);
      expect(
        find.text(
          'Esta pasta está num disco do servidor: apagar é definitivo, não vai para o Lixo.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Vai para o Lixo, de onde o podes restaurar.'),
        findsNothing,
      );
    });

    testWidgets('o diálogo não diz que o ficheiro "vai para o Lixo"', (
      tester,
    ) async {
      await openDeleteDialog(tester);
      expect(find.text('"a.txt" vai para o Lixo.'), findsNothing);
    });

    testWidgets('depois de apagar, o snackbar diz "apagado de vez"', (
      tester,
    ) async {
      await openDeleteDialog(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Apagar'));
      await tester.pumpAndSettle();
      final del = api.requests.singleWhere((r) => r.method == 'DELETE');
      expect(del.path, '/files');
      expect(del.query?['external'], '3');
      expect(del.query?['path'], 'a.txt');
      expect(find.text('"a.txt" foi apagado de vez'), findsOneWidget);
      expect(find.text('Ver Lixo'), findsNothing);
      expect(find.textContaining('foi para o Lixo'), findsNothing);
    });

    testWidgets('cancelar o diálogo não apaga nada', (tester) async {
      await openDeleteDialog(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Cancelar'));
      await tester.pumpAndSettle();
      expect(api.requests.where((r) => r.method == 'DELETE'), isEmpty);
    });
  });
}
