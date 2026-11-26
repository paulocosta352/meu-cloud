import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/files/file_entry.dart';
import 'package:meu_cloud/features/trash/trash_repository.dart';
import 'package:meu_cloud/features/trash/trash_screen.dart';

import '../../helpers/fake_api_client.dart';

Map<String, dynamic> _item(
  int id,
  String path, {
  String type = 'file',
  int size = 100,
  int files = 1,
  String expiresAt = '2026-01-01T12:00:00Z',
}) => {
  'id': id,
  'name': path.split('/').last,
  'originalPath': path,
  'type': type,
  'size': size,
  'files': files,
  'deletedAt': '2026-01-01T10:00:00Z',
  'expiresAt': expiresAt,
};

void main() {
  late FakeApiClient api;
  late List<Map<String, dynamic>> items;

  setUp(() {
    api = FakeApiClient();
    items = [];
    api.responder = (r) async {
      if (r.method == 'GET') return {'items': items};
      if (r.path == '/trash/restore') {
        final ids = (r.data as Map)['ids'] as List;
        return {
          'restored': [
            for (final id in ids) {'id': id, 'path': 'x'},
          ],
        };
      }
      return {};
    };
  });

  group('TrashItem', () {
    test('fromJson, pasta original e tempo restante', () {
      final item = TrashItem.fromJson(_item(1, 'docs/2024/a.txt'));
      expect(item.originalFolder, 'docs/2024');
      expect(TrashItem.fromJson(_item(2, 'a.txt')).originalFolder, '');
      expect(
        item.timeLeft(DateTime.utc(2026, 1, 1, 11, 30)),
        const Duration(minutes: 30),
      );
      expect(item.timeLeft(DateTime.utc(2026, 1, 2)), Duration.zero);
    });
  });

  group('TrashRepository', () {
    test('list, restore, delete e empty usam o espaço certo', () async {
      final repo = TrashRepository(api);
      items = [_item(1, 'a.txt')];
      expect((await repo.list(Space.shared)).items.single.id, 1);
      expect(api.requests.last.query, {'space': 'shared'});

      expect(await repo.restore(Space.personal, [1]), ['x']);
      expect(api.requests.last.data, {
        'ids': [1],
      });

      await repo.deletePermanently(Space.personal, [1, 2]);
      expect(api.requests.last.path, '/trash/delete');

      await repo.empty(Space.shared);
      expect(api.requests.last.method, 'DELETE');
      expect(api.requests.last.query, {'space': 'shared'});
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

    testWidgets('Lixo vazio', (tester) async {
      await pump(tester);
      expect(find.text('O Lixo está vazio'), findsOneWidget);
      expect(find.byTooltip('Esvaziar o Lixo'), findsNothing);
    });

    testWidgets('mostra os itens, de onde vieram e quanto falta', (
      tester,
    ) async {
      items = [
        _item(1, 'docs/a.txt'),
        _item(2, 'fotos', type: 'folder', files: 3, size: 2048),
      ];
      await pump(tester);
      expect(find.text('a.txt'), findsOneWidget);
      expect(
        find.text(
          '100 B · estava em docs\nApagado de vez dentro de 1 h 20 min',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('3 ficheiro(s) · 2,0 KB'), findsOneWidget);
      expect(find.textContaining('estava em raiz'), findsOneWidget);
    });

    testWidgets('selecionar um a um e selecionar tudo', (tester) async {
      items = [_item(1, 'a.txt'), _item(2, 'b.txt')];
      await pump(tester);
      await tester.tap(find.text('a.txt'));
      await tester.pump();
      expect(find.text('1 selecionado(s)'), findsOneWidget);
      await tester.tap(find.byTooltip('Selecionar tudo'));
      await tester.pump();
      expect(find.text('2 selecionado(s)'), findsOneWidget);
      await tester.tap(find.byTooltip('Desmarcar tudo'));
      await tester.pump();
      expect(find.text('Lixo (pessoal)'), findsOneWidget);
    });

    testWidgets('restaurar os selecionados', (tester) async {
      items = [_item(1, 'a.txt'), _item(2, 'b.txt')];
      await pump(tester);
      await tester.tap(find.text('b.txt'));
      await tester.pump();
      items = [_item(1, 'a.txt')];
      await tester.tap(find.byTooltip('Restaurar'));
      await tester.pumpAndSettle();
      final restore = api.requests.singleWhere(
        (r) => r.path == '/trash/restore',
      );
      expect(restore.data, {
        'ids': [2],
      });
      expect(find.text('1 item(s) restaurado(s)'), findsOneWidget);
      expect(find.text('b.txt'), findsNothing);
    });

    testWidgets('apagar de vez pede confirmação; Cancelar não apaga', (
      tester,
    ) async {
      items = [_item(1, 'a.txt')];
      await pump(tester);
      await tester.tap(find.text('a.txt'));
      await tester.pump();
      await tester.tap(find.byTooltip('Apagar de vez'));
      await tester.pumpAndSettle();
      expect(find.text('Apagar de vez?'), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(api.requests.where((r) => r.path == '/trash/delete'), isEmpty);

      await tester.tap(find.byTooltip('Apagar de vez'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Apagar de vez'));
      await tester.pumpAndSettle();
      expect(
        api.requests.where((r) => r.path == '/trash/delete'),
        hasLength(1),
      );
    });

    testWidgets('esvaziar o Lixo', (tester) async {
      items = [_item(1, 'a.txt')];
      await pump(tester);
      await tester.tap(find.byTooltip('Esvaziar o Lixo'));
      await tester.pumpAndSettle();
      items = [];
      await tester.tap(find.widgetWithText(FilledButton, 'Apagar de vez'));
      await tester.pumpAndSettle();
      expect(api.requests.any((r) => r.method == 'DELETE'), isTrue);
      expect(find.text('O Lixo está vazio'), findsOneWidget);
    });

    testWidgets('erro da API aparece no ecrã', (tester) async {
      api.responder = (_) async =>
          throw const ApiException(code: 'X', message: 'Falhou');
      await pump(tester);
      expect(find.text('Falhou'), findsOneWidget);
    });
  });
}
