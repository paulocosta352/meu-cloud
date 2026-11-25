import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/files/file_entry.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/features/files/files_screen.dart';

import '../../helpers/fake_api_client.dart';

Map<String, dynamic> _entry(String path, {bool folder = false}) => {
  'name': path.split('/').last,
  'path': path,
  'type': folder ? 'folder' : 'file',
  if (!folder) 'size': 2048,
  if (folder) 'itemCount': 0,
  'modifiedAt': '2026-01-01T00:00:00Z',
};

void main() {
  late FakeApiClient api;
  late List<Map<String, dynamic>> results;
  late bool truncated;

  setUp(() {
    api = FakeApiClient();
    results = [];
    truncated = false;
    api.responder = (r) async {
      if (r.path == '/files/search') {
        return {'entries': results, 'truncated': truncated};
      }
      final path = r.query!['path'];
      if (path == '') {
        return {
          'entries': [_entry('fotos', folder: true), _entry('a.txt')],
        };
      }
      return {'entries': <dynamic>[]};
    };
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

  Future<void> typeQuery(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pump(
      const Duration(milliseconds: 350),
    ); // espera pelo debounce
    await tester.pumpAndSettle();
  }

  List<RecordedRequest> searches() =>
      api.requests.where((r) => r.path == '/files/search').toList();

  testWidgets('a lupa abre a caixa de pesquisa, com dica da pasta', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Pesquisar'));
    await tester.pumpAndSettle();
    expect(find.text('Pesquisar em todo o espaço'), findsOneWidget);
    // Enquanto não se escreve nada, continua a ver-se a pasta atual.
    expect(find.text('a.txt'), findsOneWidget);
    expect(searches(), isEmpty);
  });

  testWidgets('pesquisa depois de parar de escrever (um só pedido)', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Pesquisar'));
    await tester.pumpAndSettle();
    results = [_entry('fotos/2024/praia.jpg')];

    await tester.enterText(find.byType(TextField), 'pr');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(find.byType(TextField), 'praia');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    expect(searches(), hasLength(1));
    expect(searches().single.query, {
      'space': 'personal',
      'path': '',
      'q': 'praia',
    });
    expect(find.text('praia.jpg'), findsOneWidget);
    expect(find.text('Em fotos/2024 · 2,0 KB'), findsOneWidget);
  });

  testWidgets('resultado na raiz mostra "Em raiz"', (tester) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Pesquisar'));
    await tester.pumpAndSettle();
    results = [_entry('a.txt')];
    await typeQuery(tester, 'a');
    expect(find.text('Em raiz · 2,0 KB'), findsOneWidget);
  });

  testWidgets('sem resultados', (tester) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Pesquisar'));
    await tester.pumpAndSettle();
    await typeQuery(tester, 'xyz');
    expect(find.text('Nenhum resultado para "xyz"'), findsOneWidget);
  });

  testWidgets('avisa quando há mais resultados do que os mostrados', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Pesquisar'));
    await tester.pumpAndSettle();
    results = [_entry('a.txt')];
    truncated = true;
    await typeQuery(tester, 'a');
    expect(
      find.text(
        'Há mais resultados. Escreve mais palavras para afinar a pesquisa.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('pesquisa a partir da pasta atual', (tester) async {
    await pump(tester);
    await tester.tap(find.text('fotos'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Pesquisar'));
    await tester.pumpAndSettle();
    expect(find.text('Pesquisar em "fotos"'), findsOneWidget);
    await typeQuery(tester, 'praia');
    expect(searches().single.query!['path'], 'fotos');
  });

  testWidgets('tocar numa pasta dos resultados abre-a e fecha a pesquisa', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Pesquisar'));
    await tester.pumpAndSettle();
    results = [_entry('fotos/2024', folder: true)];
    await typeQuery(tester, '20');
    await tester.tap(find.text('2024'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(api.requests.last.path, '/files');
    expect(api.requests.last.query!['path'], 'fotos/2024');
  });

  testWidgets('Limpar e Fechar pesquisa voltam à lista da pasta', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Pesquisar'));
    await tester.pumpAndSettle();
    results = [_entry('x/praia.jpg')];
    await typeQuery(tester, 'praia');
    await tester.tap(find.byTooltip('Limpar'));
    await tester.pumpAndSettle();
    expect(find.text('praia.jpg'), findsNothing);
    expect(find.text('a.txt'), findsOneWidget);

    await tester.tap(find.byTooltip('Fechar pesquisa'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Meu Cloud'), findsOneWidget);
  });

  testWidgets('selecionar resultados funciona (ex.: para apagar)', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Pesquisar'));
    await tester.pumpAndSettle();
    results = [_entry('x/a.jpg'), _entry('y/b.jpg')];
    await typeQuery(tester, 'jpg');
    await tester.tap(find.byTooltip('Selecionar'));
    await tester.pump();
    await tester.tap(find.byTooltip('Selecionar tudo'));
    await tester.pump();
    expect(find.text('2 selecionado(s)'), findsOneWidget);
  });

  testWidgets('erro na pesquisa aparece no ecrã', (tester) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Pesquisar'));
    await tester.pumpAndSettle();
    final ok = api.responder;
    api.responder = (r) async {
      if (r.path == '/files/search') {
        throw const ApiException(code: 'X', message: 'Falhou a pesquisa');
      }
      return ok(r);
    };
    await typeQuery(tester, 'a');
    expect(find.text('Falhou a pesquisa'), findsOneWidget);
  });

  group('repositório e modelo', () {
    test('search devolve entradas e truncated', () async {
      results = [_entry('a/b.txt')];
      truncated = true;
      final r = await FilesRepository(api).search(Space.shared, 'a', 'b');
      expect(r.entries.single.path, 'a/b.txt');
      expect(r.truncated, isTrue);
      expect(api.requests.single.query, {
        'space': 'shared',
        'path': 'a',
        'q': 'b',
      });
    });

    test('parentFolder', () {
      expect(FileEntry.fromJson(_entry('a/b/c.txt')).parentFolder, 'a/b');
      expect(FileEntry.fromJson(_entry('c.txt')).parentFolder, '');
    });
  });
}
