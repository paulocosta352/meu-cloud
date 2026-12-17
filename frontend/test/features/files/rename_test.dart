import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/features/files/files_screen.dart';

import '../../helpers/fake_api_client.dart';

Map<String, dynamic> _entry(String name, {bool folder = false}) => {
  'name': name,
  'path': 'docs/$name',
  'type': folder ? 'folder' : 'file',
  if (!folder) 'size': 1,
  if (folder) 'itemCount': 0,
  'modifiedAt': '2026-01-01T00:00:00Z',
};

void main() {
  late FakeApiClient api;
  late List<Map<String, dynamic>> entries;

  setUp(() {
    api = FakeApiClient();
    entries = [
      _entry('foto.jpg'),
      _entry('outra.txt'),
      _entry('pasta.v2', folder: true),
    ];
    api.responder = (r) async =>
        r.method == 'GET' ? {'entries': entries} : <String, dynamic>{};
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: FilesScreen(
          files: FilesRepository(api),
          user: const User(id: 1, username: 'paulo', role: 'user'),
          onLogout: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openRename(WidgetTester tester, String name) async {
    await tester.longPress(find.text(name));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mudar o nome'));
    await tester.pumpAndSettle();
  }

  TextField field(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField));

  testWidgets(
    'o diálogo vem preenchido, com o nome selecionado sem a extensão',
    (tester) async {
      await pump(tester);
      await openRename(tester, 'foto.jpg');
      final c = field(tester).controller!;
      expect(c.text, 'foto.jpg');
      expect(c.selection, const TextSelection(baseOffset: 0, extentOffset: 4));
    },
  );

  testWidgets('nas pastas seleciona o nome todo (o ponto não é extensão)', (
    tester,
  ) async {
    await pump(tester);
    await openRename(tester, 'pasta.v2');
    final c = field(tester).controller!;
    expect(c.selection.extentOffset, 'pasta.v2'.length);
  });

  testWidgets('Guardar envia o pedido e recarrega a lista', (tester) async {
    await pump(tester);
    await openRename(tester, 'foto.jpg');
    await tester.enterText(find.byType(TextField), '  praia.jpg ');
    entries = [_entry('praia.jpg')];
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    final r = api.requests.singleWhere((r) => r.path == '/files/rename');
    expect(r.query, {'space': 'personal'});
    expect(r.data, {'path': 'docs/foto.jpg', 'name': 'praia.jpg'});
    expect(find.text('praia.jpg'), findsOneWidget);
  });

  testWidgets('Cancelar, nome vazio ou igual não fazem pedido', (tester) async {
    await pump(tester);
    await openRename(tester, 'foto.jpg');
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();

    await openRename(tester, 'foto.jpg');
    await tester.enterText(find.byType(TextField), '   ');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    await openRename(tester, 'foto.jpg');
    await tester.tap(find.text('Guardar')); // unchanged
    await tester.pumpAndSettle();

    expect(api.requests.where((r) => r.path == '/files/rename'), isEmpty);
  });

  testWidgets('Enter no teclado também guarda', (tester) async {
    await pump(tester);
    await openRename(tester, 'outra.txt');
    await tester.enterText(find.byType(TextField), 'nova.txt');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(api.requests.where((r) => r.path == '/files/rename'), hasLength(1));
  });

  testWidgets('nome já existente: mostra o erro do servidor', (tester) async {
    await pump(tester);
    api.responder = (r) async {
      if (r.path == '/files/rename') {
        throw const ApiException(
          code: 'ALREADY_EXISTS',
          message: 'Já existe um ficheiro ou pasta com esse nome',
          statusCode: 409,
        );
      }
      return {'entries': entries};
    };
    await openRename(tester, 'foto.jpg');
    await tester.enterText(find.byType(TextField), 'outra.txt');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(
      find.text('Já existe um ficheiro ou pasta com esse nome'),
      findsOneWidget,
    );
  });

  testWidgets('na seleção, "Mudar o nome" só fica ativo com um item', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Selecionar'));
    await tester.pump();
    IconButton button() => tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.drive_file_rename_outline),
    );
    expect(button().onPressed, isNull);

    await tester.tap(find.text('foto.jpg'));
    await tester.pump();
    expect(button().onPressed, isNotNull);

    await tester.tap(find.text('outra.txt'));
    await tester.pump();
    expect(button().onPressed, isNull);

    await tester.tap(find.text('outra.txt'));
    await tester.pump();
    await tester.tap(find.byTooltip('Mudar o nome'));
    await tester.pumpAndSettle();
    expect(find.text('Novo nome'), findsOneWidget);
  });
}
