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

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Mais opções'));
    await tester.pumpAndSettle();
  }

  List<String> photoSpaces() => [
    for (final r in api.requests)
      if (r.path == '/photos/scan') r.query!['space'] as String,
  ];

  group('ecrã largo (ícone na barra)', () {
    testWidgets('no espaço pessoal o ícone existe', (tester) async {
      await pump(tester, size: _wide);
      expect(find.byTooltip('Fotos'), findsOneWidget);
      expect(find.byIcon(Icons.photo_library), findsOneWidget);
    });

    testWidgets('tocar abre as fotos do espaço pessoal', (tester) async {
      await pump(tester, size: _wide);
      await tester.tap(find.byTooltip('Fotos'));
      await tester.pumpAndSettle();
      expect(find.byType(PhotosScreen), findsOneWidget);
      expect(photoSpaces(), ['personal']);
    });

    testWidgets('no espaço partilhado abre as fotos do partilhado', (
      tester,
    ) async {
      await pump(tester, size: _wide);
      await tester.tap(find.text('Partilhado'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Fotos'), findsOneWidget);
      await tester.tap(find.byTooltip('Fotos'));
      await tester.pumpAndSettle();
      expect(photoSpaces(), ['shared']);
    });

    testWidgets('no separador Comigo o ícone está escondido', (tester) async {
      await pump(tester, size: _wide);
      await tester.tap(find.text('Comigo'));
      await tester.pumpAndSettle();
      expect(find.text('Família'), findsOneWidget);
      expect(find.byTooltip('Fotos'), findsNothing);
    });

    testWidgets('voltar do ecrã das fotos regressa aos ficheiros', (
      tester,
    ) async {
      await pump(tester, size: _wide);
      await tester.tap(find.byTooltip('Fotos'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(PhotosScreen), findsNothing);
      expect(find.byTooltip('Fotos'), findsOneWidget);
    });
  });

  group('ecrã estreito (menu)', () {
    testWidgets('o menu tem a entrada Fotos', (tester) async {
      await pump(tester, size: _narrow);
      await openMenu(tester);
      expect(find.text('Fotos'), findsOneWidget);
    });

    testWidgets('escolher Fotos no menu abre o ecrã das fotos', (tester) async {
      await pump(tester, size: _narrow);
      await openMenu(tester);
      await tester.tap(find.text('Fotos'));
      await tester.pumpAndSettle();
      expect(find.byType(PhotosScreen), findsOneWidget);
      expect(photoSpaces(), ['personal']);
    });

    testWidgets('no espaço partilhado o menu abre as fotos do partilhado', (
      tester,
    ) async {
      await pump(tester, size: _narrow);
      await tester.tap(find.text('Partilhado'));
      await tester.pumpAndSettle();
      await openMenu(tester);
      await tester.tap(find.text('Fotos'));
      await tester.pumpAndSettle();
      expect(photoSpaces(), ['shared']);
    });

    testWidgets('no separador Comigo o menu não tem Fotos', (tester) async {
      await pump(tester, size: _narrow);
      await tester.tap(find.text('Comigo'));
      await tester.pumpAndSettle();
      await openMenu(tester);
      expect(find.text('Fotos'), findsNothing);
    });
  });
}
