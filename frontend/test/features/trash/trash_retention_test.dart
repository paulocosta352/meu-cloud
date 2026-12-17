import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/features/files/file_entry.dart';
import 'package:meu_cloud/features/trash/trash_repository.dart';
import 'package:meu_cloud/features/trash/trash_screen.dart';

import '../../helpers/fake_api_client.dart';

/// Configurable Trash retention (TRASH_RETENTION_HOURS): the server says how many hours.
void main() {
  late FakeApiClient api;
  Map<String, dynamic> response = {};

  final item = {
    'id': 1,
    'name': 'a.txt',
    'originalPath': 'a.txt',
    'type': 'file',
    'size': 10,
    'files': 1,
    'deletedAt': '2026-01-01T10:00:00Z',
    'expiresAt': '2026-01-01T12:00:00Z',
  };

  setUp(() {
    api = FakeApiClient();
    response = {
      'items': [item],
    };
    api.responder = (_) async => response;
  });

  group('TrashRepository.list', () {
    test('lê o prazo em horas', () async {
      response = {
        'items': [item],
        'retentionHours': 720,
      };
      final listing = await TrashRepository(api).list(Space.personal);
      expect(listing.retentionHours, 720);
      expect(listing.items, hasLength(1));
    });

    test('servidor sem o campo: prazo desconhecido (null)', () async {
      final listing = await TrashRepository(api).list(Space.personal);
      expect(listing.retentionHours, isNull);
    });
  });

  group('TrashScreen', () {
    Future<void> pump(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: TrashScreen(
            trash: TrashRepository(api),
            space: Space.personal,
            clock: () => DateTime.utc(2026, 1, 1, 10, 40),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('prazo de 2 horas', (tester) async {
      response = {
        'items': [item],
        'retentionHours': 2,
      };
      await pump(tester);
      expect(
        find.text(
          'Os itens são apagados de vez automaticamente 2 horas depois de irem para o Lixo.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('prazo de 720 horas aparece em dias', (tester) async {
      response = {
        'items': [item],
        'retentionHours': 720,
      };
      await pump(tester);
      expect(
        find.text(
          'Os itens são apagados de vez automaticamente 30 dias depois de irem para o Lixo.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('prazo desconhecido: frase genérica', (tester) async {
      await pump(tester);
      expect(
        find.text(
          'Os itens são apagados de vez automaticamente passado algum tempo.',
        ),
        findsOneWidget,
      );
    });
  });
}
