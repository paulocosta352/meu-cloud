import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/features/files/files_screen.dart';
import 'package:meu_cloud/features/photos/photos_screen.dart';
import 'package:meu_cloud/features/shares/shares_repository.dart';
import 'package:meu_cloud/features/trash/trash_repository.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/photos_json.dart';
import '../../helpers/home_navigation.dart';

const _wide = Size(1200, 900);
const _narrow = Size(420, 900);

void main() {
  late FakeApiClient api;

  setUp(() {
    api = FakeApiClient();
    api.responder = (r) async {
      switch (r.path) {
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
            'disks': <dynamic>[],
          };
        case '/files':
          return {'entries': <dynamic>[]};
        case '/photos/scan':
        case '/photos/status':
          return photosStatusJson('done');
        case '/photos':
          return {'items': <dynamic>[], 'total': 0};
        case '/photos/places':
          return {'places': <dynamic>[]};
      }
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

  List<String> photoSpaces() => [
    for (final r in api.requests)
      if (r.path == '/photos/scan') r.query!['space'] as String,
  ];

  // As Fotos são um separador da navegação principal: barra lateral no ecrã
  // largo, barra em baixo no telemóvel. Os testes correm nos dois tamanhos.
  for (final (name, size) in [
    ('ecrã largo', _wide),
    ('ecrã estreito', _narrow),
  ]) {
    group('$name (separador Fotos)', () {
      testWidgets('o separador existe', (tester) async {
        await pump(tester, size: size);
        expect(
          find.descendant(
            of: find.byWidgetPredicate(
              (w) => w is NavigationBar || w is NavigationRail,
            ),
            matching: find.text('Fotos'),
          ),
          findsOneWidget,
        );
      });

      testWidgets('só carrega as fotos quando se abre o separador', (
        tester,
      ) async {
        await pump(tester, size: size);
        expect(photoSpaces(), isEmpty);
        await tapHomeTab(tester, 'Fotos');
        expect(find.byType(PhotosScreen), findsOneWidget);
        expect(photoSpaces(), ['personal']);
      });

      testWidgets('no espaço partilhado mostra as fotos do partilhado', (
        tester,
      ) async {
        await pump(tester, size: size);
        await tester.tap(find.text('Partilhado'));
        await tester.pumpAndSettle();
        await tapHomeTab(tester, 'Fotos');
        expect(photoSpaces(), ['shared']);
      });

      testWidgets('no separador Comigo mostra as fotos pessoais', (
        tester,
      ) async {
        await pump(tester, size: size);
        await tester.tap(find.text('Comigo'));
        await tester.pumpAndSettle();
        await tapHomeTab(tester, 'Fotos');
        expect(photoSpaces(), ['personal']);
      });

      testWidgets('"voltar" nas Fotos regressa aos ficheiros', (tester) async {
        await pump(tester, size: size);
        await tapHomeTab(tester, 'Fotos');
        final popped = await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(popped, isTrue); // a app não fechou
        expect(find.text('Comigo'), findsOneWidget); // a lista está à vista
      });
    });
  }
}
