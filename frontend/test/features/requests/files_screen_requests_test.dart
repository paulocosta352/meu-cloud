import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/features/files/files_screen.dart';
import 'package:meu_cloud/features/requests/requests_repository.dart';
import 'package:meu_cloud/features/requests/requests_screens.dart';
import 'package:meu_cloud/features/shares/shares_repository.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/request_json.dart';
import '../../helpers/home_navigation.dart';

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

/// "Request files" in the folder menu and "My requests" in the files screen.
void main() {
  late FakeApiClient api;
  var entries = <Map<String, dynamic>>[];

  setUp(() {
    api = FakeApiClient();
    entries = [_folder('docs'), _file('nota.txt')];
    api.responder = (r) async {
      if (r.path == '/shares/incoming') {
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
          'disks': <Object>[],
        };
      }
      if (r.method == 'GET' && r.path == '/files') {
        return {
          'entries': r.query?['share'] == '7' ? [_folder('fotos')] : entries,
        };
      }
      if (r.method == 'GET' && r.path == '/file-requests') {
        return {'requests': <Object>[]};
      }
      if (r.method == 'POST' && r.path == '/file-requests') {
        return {'request': requestJson(path: 'docs', title: 'docs')};
      }
      return {};
    };
  });

  Future<void> pump(
    WidgetTester tester, {
    bool withRequests = true,
    double width = 400,
  }) async {
    tester.view.physicalSize = Size(width, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: FilesScreen(
          files: FilesRepository(api),
          user: const User(id: 1, username: 'paulo', role: 'user'),
          onLogout: () {},
          shares: SharesRepository(api),
          requests: withRequests ? FileRequestsRepository(api) : null,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Opens the "More actions" menu of the [name] row.
  Future<void> openRowMenu(WidgetTester tester, String name) async {
    final row = find.ancestor(
      of: find.text(name),
      matching: find.byType(ListTile),
    );
    await tester.tap(
      find.descendant(of: row.first, matching: find.byTooltip('Mais ações')),
    );
    await tester.pumpAndSettle();
  }

  group('"Pedir ficheiros" no menu', () {
    testWidgets('aparece no menu de uma pasta e abre o diálogo', (
      tester,
    ) async {
      await pump(tester);
      await openRowMenu(tester, 'docs');
      expect(find.text('Pedir ficheiros'), findsOneWidget);

      await tester.tap(find.text('Pedir ficheiros'));
      await tester.pumpAndSettle();
      expect(find.byType(CreateRequestDialog), findsOneWidget);
      expect(find.text('Pedir ficheiros para "docs"'), findsOneWidget);
    });

    testWidgets('criar envia a pasta e o espaço pessoal', (tester) async {
      await pump(tester);
      await openRowMenu(tester, 'docs');
      await tester.tap(find.text('Pedir ficheiros'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Criar link'));
      await tester.pumpAndSettle();

      final sent = api.requests.singleWhere(
        (r) => r.method == 'POST' && r.path == '/file-requests',
      );
      expect(sent.query, {'space': 'personal'});
      expect((sent.data! as Map)['path'], 'docs');
      expect((sent.data! as Map)['title'], 'docs');
      expect(find.text('http://fake/r/1.abc'), findsOneWidget);
    });

    testWidgets('no separador Partilhado pede no espaço partilhado', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.text('Partilhado'));
      await tester.pumpAndSettle();
      await openRowMenu(tester, 'docs');
      await tester.tap(find.text('Pedir ficheiros'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Criar link'));
      await tester.pumpAndSettle();
      final sent = api.requests.singleWhere(
        (r) => r.method == 'POST' && r.path == '/file-requests',
      );
      expect(sent.query, {'space': 'shared'});
    });

    testWidgets('não aparece no menu de um ficheiro', (tester) async {
      await pump(tester);
      await openRowMenu(tester, 'nota.txt');
      expect(find.text('Pedir ficheiros'), findsNothing);
      // The menu really opened (it has other actions).
      expect(find.text('Mudar o nome'), findsOneWidget);
    });

    testWidgets('não aparece no separador Comigo', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Comigo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Família'));
      await tester.pumpAndSettle();
      expect(find.text('fotos'), findsOneWidget);
      await openRowMenu(tester, 'fotos');
      expect(find.text('Pedir ficheiros'), findsNothing);
    });

    testWidgets('sem repositório de pedidos o item não existe', (tester) async {
      await pump(tester, withRequests: false);
      await openRowMenu(tester, 'docs');
      expect(find.text('Pedir ficheiros'), findsNothing);
      expect(find.text('Mudar o nome'), findsOneWidget);
    });
  });

  group('"Os meus pedidos"', () {
    testWidgets('em "Mais opções" (ecrã estreito) abre a lista', (
      tester,
    ) async {
      await pump(tester);
      await tapHomeTab(tester, 'Mais');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Os meus pedidos'));
      await tester.pumpAndSettle();
      expect(find.byType(MyRequestsScreen), findsOneWidget);
      expect(
        api.requests.where(
          (r) => r.method == 'GET' && r.path == '/file-requests',
        ),
        hasLength(1),
      );
    });

    testWidgets('como ícone na barra (ecrã largo) abre a lista', (
      tester,
    ) async {
      await pump(tester, width: 1200);
      await openFromMore(tester, 'Os meus pedidos');
      await tester.pumpAndSettle();
      expect(find.byType(MyRequestsScreen), findsOneWidget);
    });

    testWidgets('sem repositório de pedidos não há entrada no menu', (
      tester,
    ) async {
      await pump(tester, withRequests: false);
      await tapHomeTab(tester, 'Mais');
      await tester.pumpAndSettle();
      expect(find.text('Os meus pedidos'), findsNothing);
    });

    testWidgets('sem repositório de pedidos não há ícone no ecrã largo', (
      tester,
    ) async {
      await pump(tester, withRequests: false, width: 1200);
      await tapHomeTab(tester, 'Mais');
      expect(moreItem('Os meus pedidos'), findsNothing);
    });
  });
}
