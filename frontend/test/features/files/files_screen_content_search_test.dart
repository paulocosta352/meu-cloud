import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/features/files/files_screen.dart';
import 'package:meu_cloud/features/shares/shares_repository.dart';

import '../../helpers/fake_api_client.dart';

Map<String, dynamic> _entry(String path, {bool folder = false}) => {
  'name': path.split('/').last,
  'path': path,
  'type': folder ? 'folder' : 'file',
  if (!folder) 'size': 2048,
  if (folder) 'itemCount': 0,
  'modifiedAt': '2026-01-01T00:00:00Z',
};

Map<String, dynamic> _hit(String path, String snippet) => {
  'path': path,
  'name': path.split('/').last,
  'snippet': snippet,
};

void main() {
  late FakeApiClient api;
  late List<Map<String, dynamic>> nameResults;
  late List<Map<String, dynamic>> contentResults;
  Object? contentError;

  setUp(() {
    api = FakeApiClient();
    nameResults = [];
    contentResults = [];
    contentError = null;
    api.responder = (r) async {
      switch (r.path) {
        case '/files/search':
          return {'entries': nameResults, 'truncated': false};
        case '/content/scan':
          return {'state': 'scanning'};
        case '/content/search':
          if (contentError != null) throw contentError!;
          return {'results': contentResults};
        case '/shares/incoming':
          return {
            'shares': [
              {
                'id': 7,
                'name': 'Família',
                'owner': 'ana',
                'user': 'rui',
                'canEdit': false,
                'createdAt': '2026-11-26T10:00:00.000Z',
              },
            ],
          };
        case '/files':
          final path = r.query!['path'];
          if (r.query!['share'] == '7') {
            return {
              'entries': [_entry('foto.jpg')],
            };
          }
          return {
            'entries': path == ''
                ? [_entry('docs', folder: true), _entry('a.txt')]
                : [_entry('docs/b.txt')],
          };
      }
      return {};
    };
  });

  Future<void> pump(WidgetTester tester, {bool withShares = false}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: FilesScreen(
          files: FilesRepository(api),
          user: const User(id: 1, username: 'paulo', role: 'user'),
          onLogout: () {},
          shares: withShares ? SharesRepository(api) : null,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openSearch(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Pesquisar'));
    await tester.pumpAndSettle();
  }

  Future<void> typeQuery(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
  }

  List<RecordedRequest> requestsTo(String path) =>
      api.requests.where((r) => r.path == path).toList();

  group('atualizar o índice', () {
    testWidgets('abrir a pesquisa chama /content/scan do espaço pessoal', (
      tester,
    ) async {
      await pump(tester);
      expect(requestsTo('/content/scan'), isEmpty);
      await openSearch(tester);
      final scans = requestsTo('/content/scan');
      expect(scans, hasLength(1));
      expect(scans.single.method, 'POST');
      expect(scans.single.query, {'space': 'personal'});
    });

    testWidgets('no espaço partilhado atualiza o índice do partilhado', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.text('Partilhado'));
      await tester.pumpAndSettle();
      await openSearch(tester);
      expect(requestsTo('/content/scan').single.query, {'space': 'shared'});
    });

    testWidgets('se o scan falhar a pesquisa abre na mesma', (tester) async {
      final base = api.responder;
      api.responder = (r) => r.path == '/content/scan'
          ? throw const ApiException(
              code: 'X',
              message: 'sem scan',
              statusCode: 500,
            )
          : base(r);
      await pump(tester);
      await openSearch(tester);
      expect(find.text('Pesquisar em todo o espaço'), findsOneWidget);
    });

    testWidgets(
      'no separador "Comigo" não chama o scan nem a pesquisa de texto',
      (tester) async {
        await pump(tester, withShares: true);
        await tester.tap(find.text('Comigo'));
        await tester.pumpAndSettle();
        await openSearch(tester);
        await typeQuery(tester, 'contrato');
        expect(requestsTo('/content/scan'), isEmpty);
        expect(requestsTo('/content/search'), isEmpty);
        expect(find.text('Dentro dos ficheiros'), findsNothing);
      },
    );

    testWidgets('dentro de uma pasta partilhada comigo também não', (
      tester,
    ) async {
      await pump(tester, withShares: true);
      await tester.tap(find.text('Comigo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Família'));
      await tester.pumpAndSettle();
      await openSearch(tester);
      await typeQuery(tester, 'contrato');
      expect(requestsTo('/content/scan'), isEmpty);
      expect(requestsTo('/content/search'), isEmpty);
    });
  });

  group('secção "Dentro dos ficheiros"', () {
    testWidgets('pede /content/search com o espaço, o texto e a pasta', (
      tester,
    ) async {
      await pump(tester);
      await openSearch(tester);
      await typeQuery(tester, 'contrato');
      final searches = requestsTo('/content/search');
      expect(searches, hasLength(1));
      expect(searches.single.query, {
        'space': 'personal',
        'q': 'contrato',
        'path': '',
      });
    });

    testWidgets('pesquisa a partir da pasta atual', (tester) async {
      await pump(tester);
      await tester.tap(find.text('docs'));
      await tester.pumpAndSettle();
      await openSearch(tester);
      await typeQuery(tester, 'contrato');
      expect(requestsTo('/content/search').single.query!['path'], 'docs');
    });

    testWidgets('aparece por baixo dos resultados pelo nome', (tester) async {
      nameResults = [_entry('contrato.txt')];
      contentResults = [_hit('docs/nota.txt', 'ver o «contrato» assinado')];
      await pump(tester);
      await openSearch(tester);
      await typeQuery(tester, 'contrato');
      expect(find.text('contrato.txt'), findsOneWidget);
      expect(find.text('Dentro dos ficheiros'), findsOneWidget);
      expect(find.text('nota.txt'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Dentro dos ficheiros')).dy,
        greaterThan(tester.getTopLeft(find.text('contrato.txt')).dy),
      );
    });

    testWidgets('sem resultados pelo nome mostra a mensagem e a secção', (
      tester,
    ) async {
      contentResults = [_hit('docs/nota.txt', 'ver o «contrato» assinado')];
      await pump(tester);
      await openSearch(tester);
      await typeQuery(tester, 'contrato');
      expect(find.text('Nenhum resultado para "contrato"'), findsOneWidget);
      expect(find.text('Dentro dos ficheiros'), findsOneWidget);
      expect(find.text('nota.txt'), findsOneWidget);
    });

    testWidgets('sem nada em lado nenhum só mostra a mensagem', (tester) async {
      await pump(tester);
      await openSearch(tester);
      await typeQuery(tester, 'xyz');
      expect(find.text('Nenhum resultado para "xyz"'), findsOneWidget);
      expect(find.text('Dentro dos ficheiros'), findsNothing);
    });

    testWidgets(
      'se a pesquisa de texto falhar, os resultados pelo nome ficam',
      (tester) async {
        nameResults = [_entry('contrato.txt')];
        contentError = const ApiException(
          code: 'X',
          message: 'falhou',
          statusCode: 500,
        );
        await pump(tester);
        await openSearch(tester);
        await typeQuery(tester, 'contrato');
        expect(find.text('contrato.txt'), findsOneWidget);
        expect(find.text('Dentro dos ficheiros'), findsNothing);
        expect(find.text('falhou'), findsNothing);
      },
    );

    testWidgets('sem escrever nada a secção não aparece', (tester) async {
      await pump(tester);
      await openSearch(tester);
      expect(requestsTo('/content/search'), isEmpty);
      expect(find.text('Dentro dos ficheiros'), findsNothing);
    });

    testWidgets('fechar a pesquisa esconde a secção', (tester) async {
      contentResults = [_hit('docs/nota.txt', 'o «contrato»')];
      await pump(tester);
      await openSearch(tester);
      await typeQuery(tester, 'contrato');
      expect(find.text('Dentro dos ficheiros'), findsOneWidget);
      await tester.tap(find.byTooltip('Fechar pesquisa'));
      await tester.pumpAndSettle();
      expect(find.text('Dentro dos ficheiros'), findsNothing);
    });
  });

  group('abrir um resultado', () {
    testWidgets('tocar abre a pasta onde o ficheiro está e fecha a pesquisa', (
      tester,
    ) async {
      contentResults = [_hit('docs/nota.txt', 'o «contrato»')];
      await pump(tester);
      await openSearch(tester);
      await typeQuery(tester, 'contrato');
      await tester.tap(find.text('nota.txt'));
      await tester.pumpAndSettle();
      expect(
        api.requests.where((r) => r.path == '/files').last.query!['path'],
        'docs',
      );
      expect(find.text('Dentro dos ficheiros'), findsNothing);
      expect(find.text('Pesquisar em todo o espaço'), findsNothing);
      expect(find.text('docs/b.txt'), findsNothing);
      expect(find.text('b.txt'), findsOneWidget);
    });

    testWidgets('um ficheiro na raiz abre a raiz', (tester) async {
      contentResults = [_hit('a.txt', 'o «contrato»')];
      nameResults = [_entry('outro.txt')];
      await pump(tester);
      await tester.tap(find.text('docs'));
      await tester.pumpAndSettle();
      await openSearch(tester);
      await typeQuery(tester, 'contrato');
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is ListTile && (w.title as Text).data == 'a.txt',
        ),
      );
      await tester.pumpAndSettle();
      expect(
        api.requests.where((r) => r.path == '/files').last.query!['path'],
        '',
      );
    });
  });
}
