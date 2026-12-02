import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/files/file_entry.dart';
import 'package:meu_cloud/features/files/file_thumbnail.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/features/files/files_screen.dart';
import 'package:meu_cloud/features/trash/trash_repository.dart';
import 'package:meu_cloud/features/trash/trash_screen.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/home_navigation.dart';

/// Testes das funcionalidades "tipo Explorador": seleção, apagar vários,
/// ordenação, vistas, miniaturas e Lixo.

Map<String, dynamic> _entry(
  String name, {
  bool folder = false,
  int size = 10,
  String? mime,
  int? items,
  String modified = '2026-01-01T00:00:00Z',
}) => {
  'name': name,
  'path': name,
  'type': folder ? 'folder' : 'file',
  if (!folder) 'size': size,
  'mimeType': mime,
  'itemCount': ?items,
  'modifiedAt': modified,
};

const _user = User(id: 1, username: 'paulo', role: 'user');

void main() {
  late FakeApiClient api;
  late List<Map<String, dynamic>> entries;

  setUp(() {
    api = FakeApiClient();
    entries = [];
    api.responder = (r) async {
      if (r.method == 'GET' && r.path == '/files') return {'entries': entries};
      if (r.method == 'GET' && r.path == '/trash') {
        return {'items': <dynamic>[]};
      }
      return {};
    };
  });

  Future<FilesRepository> pump(WidgetTester tester, {Size? size}) async {
    if (size != null) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }
    final files = FilesRepository(api);
    await tester.pumpWidget(
      MaterialApp(
        home: FilesScreen(
          files: files,
          user: _user,
          onLogout: () {},
          trash: TrashRepository(api),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return files;
  }

  List<String> namesOnScreen(WidgetTester tester, List<String> names) {
    final found = names
        .where((n) => find.text(n).evaluate().isNotEmpty)
        .toList();
    found.sort(
      (a, b) => tester
          .getTopLeft(find.text(a))
          .dy
          .compareTo(tester.getTopLeft(find.text(b)).dy),
    );
    return found;
  }

  group('seleção', () {
    testWidgets('botão Selecionar mostra caixas; tocar marca em vez de abrir', (
      tester,
    ) async {
      entries = [_entry('docs', folder: true, items: 0), _entry('a.txt')];
      await pump(tester);
      await tester.tap(find.byTooltip('Selecionar'));
      await tester.pump();
      expect(find.byType(Checkbox), findsNWidgets(2));
      expect(find.text('0 selecionado(s)'), findsOneWidget);

      await tester.tap(find.text('docs'));
      await tester.pump();
      expect(find.text('1 selecionado(s)'), findsOneWidget);
      // Não abriu a pasta: só houve o pedido inicial.
      expect(api.requests.where((r) => r.path == '/files'), hasLength(1));
    });

    testWidgets('Selecionar tudo e Desmarcar tudo', (tester) async {
      entries = [_entry('a.txt'), _entry('b.txt'), _entry('c.txt')];
      await pump(tester);
      await tester.tap(find.byTooltip('Selecionar'));
      await tester.pump();
      await tester.tap(find.byTooltip('Selecionar tudo'));
      await tester.pump();
      expect(find.text('3 selecionado(s)'), findsOneWidget);
      await tester.tap(find.byTooltip('Desmarcar tudo'));
      await tester.pump();
      expect(find.text('0 selecionado(s)'), findsOneWidget);
    });

    testWidgets(
      '"Selecionar" no menu da linha entra em seleção com ela marcada',
      (tester) async {
        entries = [_entry('a.txt'), _entry('b.txt')];
        await pump(tester);
        await tester.longPress(find.text('b.txt'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Selecionar'));
        await tester.pumpAndSettle();
        expect(find.text('1 selecionado(s)'), findsOneWidget);
      },
    );

    testWidgets('Cancelar seleção sai do modo e limpa', (tester) async {
      entries = [_entry('a.txt')];
      await pump(tester);
      await tester.tap(find.byTooltip('Selecionar'));
      await tester.pump();
      await tester.tap(find.text('a.txt'));
      await tester.pump();
      await tester.tap(find.byTooltip('Cancelar seleção'));
      await tester.pump();
      expect(find.byType(Checkbox), findsNothing);
      expect(find.text('Meu Cloud'), findsOneWidget);
    });

    testWidgets('apagar vários: um só pedido, aviso das pastas com conteúdo', (
      tester,
    ) async {
      entries = [
        _entry('cheia', folder: true, items: 4),
        _entry('vazia', folder: true, items: 0),
        _entry('a.txt'),
      ];
      await pump(tester);
      await tester.tap(find.byTooltip('Selecionar'));
      await tester.pump();
      await tester.tap(find.byTooltip('Selecionar tudo'));
      await tester.pump();
      await tester.tap(find.byTooltip('Apagar selecionados'));
      await tester.pumpAndSettle();

      expect(find.text('3 itens vão para o Lixo.'), findsOneWidget);
      expect(
        find.text(
          'A pasta "cheia" tem 4 item(s) dentro. Tudo o que tem dentro '
          'também vai para o Lixo.',
        ),
        findsOneWidget,
      );
      entries = [];
      await tester.tap(find.widgetWithText(FilledButton, 'Apagar'));
      await tester.pumpAndSettle();

      final trash = api.requests.singleWhere((r) => r.path == '/files/trash');
      expect(trash.query, {'space': 'personal'});
      expect(trash.data, {
        'paths': ['cheia', 'vazia', 'a.txt'],
      });
      expect(find.text('3 itens foram para o Lixo'), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing); // saiu da seleção
    });

    testWidgets('várias pastas com conteúdo: aviso lista os nomes', (
      tester,
    ) async {
      entries = [
        _entry('p1', folder: true, items: 1),
        _entry('p2', folder: true, items: 2),
      ];
      await pump(tester);
      await tester.tap(find.byTooltip('Selecionar'));
      await tester.pump();
      await tester.tap(find.byTooltip('Selecionar tudo'));
      await tester.pump();
      await tester.tap(find.byTooltip('Apagar selecionados'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          '2 pastas têm conteúdo (p1, p2). Tudo o que têm dentro também '
          'vai para o Lixo.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('sem nada selecionado, Apagar está desativado', (tester) async {
      entries = [_entry('a.txt')];
      await pump(tester);
      await tester.tap(find.byTooltip('Selecionar'));
      await tester.pump();
      final button = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.delete_outline),
      );
      expect(button.onPressed, isNull);
    });
  });

  group('ordenação', () {
    final names = ['b.txt', 'a.txt', 'c.txt'];

    setUp(() {
      entries = [
        _entry('b.txt', size: 300, modified: '2026-01-02T00:00:00Z'),
        _entry('a.txt', size: 100, modified: '2026-01-03T00:00:00Z'),
        _entry('c.txt', size: 200, modified: '2026-01-01T00:00:00Z'),
      ];
    });

    testWidgets('por defeito, por nome', (tester) async {
      await pump(tester);
      expect(namesOnScreen(tester, names), ['a.txt', 'b.txt', 'c.txt']);
    });

    testWidgets('menu Ordenar: Tamanho e Decrescente', (tester) async {
      await pump(tester);
      await tester.tap(find.byTooltip('Ordenar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tamanho').last);
      await tester.pumpAndSettle();
      expect(namesOnScreen(tester, names), ['a.txt', 'c.txt', 'b.txt']);

      await tester.tap(find.byTooltip('Ordenar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Decrescente'));
      await tester.pumpAndSettle();
      expect(namesOnScreen(tester, names), ['b.txt', 'c.txt', 'a.txt']);
    });

    testWidgets('cabeçalho de Detalhes: clicar na coluna ordena e inverte', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.text('Data de modificação'));
      await tester.pumpAndSettle();
      expect(namesOnScreen(tester, names), ['c.txt', 'b.txt', 'a.txt']);
      expect(find.byIcon(Icons.arrow_upward), findsOneWidget);

      await tester.tap(find.text('Data de modificação'));
      await tester.pumpAndSettle();
      expect(namesOnScreen(tester, names), ['a.txt', 'b.txt', 'c.txt']);
      expect(find.byIcon(Icons.arrow_downward), findsOneWidget);
    });
  });

  group('vistas', () {
    testWidgets('Detalhes em ecrã largo mostra colunas Tipo e Tamanho', (
      tester,
    ) async {
      entries = [
        _entry('a.txt', size: 2048),
        _entry('p', folder: true, items: 3),
      ];
      await pump(tester);
      expect(find.text('Tipo'), findsOneWidget);
      expect(find.text('Ficheiro TXT'), findsOneWidget);
      expect(find.text('2,0 KB'), findsOneWidget);
      expect(find.text('3 item(s)'), findsOneWidget);
      expect(find.text('Pasta'), findsOneWidget);
    });

    testWidgets('Detalhes em ecrã estreito: sem cabeçalho, info no subtítulo', (
      tester,
    ) async {
      entries = [_entry('a.txt', size: 2048)];
      await pump(tester, size: const Size(400, 800));
      expect(find.text('Tipo'), findsNothing);
      const iso = '2026-01-01T00:00:00Z';
      expect(
        find.text('2,0 KB · ${_localDate(iso)} ${_localTime(iso)}'),
        findsOneWidget,
      );
    });

    testWidgets(
      'ecrã estreito: Lixo e Sair estão no separador "Mais", não na barra de cima',
      (tester) async {
        await pump(tester, size: const Size(400, 800));
        expect(find.byTooltip('Lixo'), findsNothing);
        expect(find.byType(NavigationBar), findsOneWidget);
        await tapHomeTab(tester, 'Mais');
        expect(moreItem('Lixo'), findsOneWidget);
        expect(moreItem('Sair (paulo)'), findsOneWidget);
      },
    );

    testWidgets('Ícones grandes mostra uma grelha', (tester) async {
      entries = [_entry('a.txt'), _entry('b.txt')];
      await pump(tester);
      expect(find.byType(GridView), findsNothing);
      await tester.tap(find.byTooltip('Ver'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ícones grandes'));
      await tester.pumpAndSettle();
      expect(find.byType(GridView), findsOneWidget);
      expect(find.text('a.txt'), findsOneWidget);
    });

    testWidgets('Lista: linhas compactas sem subtítulo', (tester) async {
      entries = [_entry('a.txt')];
      await pump(tester, size: const Size(400, 800));
      await tester.tap(find.byTooltip('Ver'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lista'));
      await tester.pumpAndSettle();
      final tile = tester.widget<ListTile>(find.byType(ListTile));
      expect(tile.dense, isTrue);
      expect(tile.subtitle, isNull);
    });

    testWidgets('seleção também funciona na grelha', (tester) async {
      entries = [_entry('a.txt')];
      await pump(tester);
      await tester.tap(find.byTooltip('Ver'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ícones médios'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Selecionar'));
      await tester.pump();
      await tester.tap(find.text('a.txt'));
      await tester.pump();
      expect(find.text('1 selecionado(s)'), findsOneWidget);
    });
  });

  group('miniaturas', () {
    testWidgets('pede miniaturas só de fotos e vídeos, no espaço certo', (
      tester,
    ) async {
      entries = [
        _entry('f.jpg', mime: 'image/jpeg'),
        _entry('v.mp4', mime: 'video/mp4'),
        _entry('n.txt', mime: 'text/plain'),
        _entry('p', folder: true, items: 0),
      ];
      await pump(tester);
      final paths = api.bytesRequests.map((r) => r.query!['path']).toSet();
      expect(paths, {'f.jpg', 'v.mp4'});
      expect(api.bytesRequests.first.path, '/files/thumbnail');
      expect(api.bytesRequests.first.query!['space'], 'personal');
      expect(api.bytesRequests.first.query!['size'], '128');
    });

    testWidgets('sem miniatura (erro do servidor) mostra o ícone', (
      tester,
    ) async {
      entries = [_entry('f.jpg', mime: 'image/jpeg')];
      await pump(tester);
      expect(find.byIcon(Icons.image), findsOneWidget);
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('com miniatura mostra a imagem', (tester) async {
      api.bytesResponder = (_) async => _png1x1;
      entries = [_entry('f.jpg', mime: 'image/jpeg')];
      await pump(tester);
      expect(find.byType(Image), findsOneWidget);
    });

    testWidgets('não repete o pedido ao redesenhar (cache)', (tester) async {
      entries = [_entry('f.jpg', mime: 'image/jpeg')];
      await pump(tester);
      final before = api.bytesRequests.length;
      await tester.tap(find.byTooltip('Ordenar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Decrescente'));
      await tester.pumpAndSettle();
      expect(api.bytesRequests.length, before);
    });

    test('iconFor', () {
      IconData icon(Map<String, dynamic> json) =>
          iconFor(FileEntry.fromJson(json));
      expect(icon(_entry('p', folder: true, items: 0)), Icons.folder);
      expect(icon(_entry('f.jpg', mime: 'image/jpeg')), Icons.image);
      expect(icon(_entry('v.mp4', mime: 'video/mp4')), Icons.movie);
      expect(icon(_entry('n.txt')), Icons.insert_drive_file);
    });
  });

  group('copiar, cortar e colar', () {
    late Map<String, List<Map<String, dynamic>>> tree;

    setUp(() {
      tree = {
        'personal:': [
          _entry('a.txt'),
          _entry('b.txt'),
          _entry('dest', folder: true, items: 0),
        ],
        'personal:dest': [],
        'shared:': [],
      };
      api.responder = (r) async {
        if (r.method == 'GET' && r.path == '/files') {
          return {
            'entries': tree['${r.query!['space']}:${r.query!['path']}'] ?? [],
          };
        }
        return {};
      };
    });

    Future<void> openFolder(WidgetTester tester, String name) async {
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
    }

    RecordedRequest transfer() => api.requests.singleWhere(
      (r) => r.path == '/files/copy' || r.path == '/files/move',
    );

    testWidgets('Copiar pelo menu da linha e colar noutra pasta', (
      tester,
    ) async {
      await pump(tester);
      await tester.longPress(find.text('a.txt'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copiar'));
      await tester.pumpAndSettle();
      expect(find.text('1 item(s) para copiar'), findsOneWidget);

      await openFolder(tester, 'dest');
      await tester.tap(find.text('Colar aqui'));
      await tester.pumpAndSettle();

      final r = transfer();
      expect(r.path, '/files/copy');
      expect(r.query, {'space': 'personal'});
      expect(r.data, {
        'paths': ['a.txt'],
        'to': {'space': 'personal', 'path': 'dest'},
      });
      expect(find.text('1 item(s) copiado(s)'), findsOneWidget);
      // Depois de copiar, ainda se pode colar outra vez.
      expect(find.text('Colar aqui'), findsOneWidget);
    });

    testWidgets('Cortar vários selecionados e colar no Partilhado (mover)', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.byTooltip('Selecionar'));
      await tester.pump();
      await tester.tap(find.text('a.txt'));
      await tester.tap(find.text('b.txt'));
      await tester.pump();
      await tester.tap(find.byTooltip('Cortar (mover)'));
      await tester.pumpAndSettle();
      expect(find.text('2 item(s) para mover'), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing); // saiu da seleção

      await tester.tap(find.text('Partilhado'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Colar aqui'));
      await tester.pumpAndSettle();

      final r = transfer();
      expect(r.path, '/files/move');
      expect(r.query, {'space': 'personal'});
      expect(r.data, {
        'paths': ['a.txt', 'b.txt'],
        'to': {'space': 'shared', 'path': ''},
      });
      expect(find.text('2 item(s) movido(s)'), findsOneWidget);
      expect(find.text('Colar aqui'), findsNothing); // mover esvazia a área
    });

    testWidgets('Cancelar esvazia a área de transferência', (tester) async {
      await pump(tester);
      await tester.longPress(find.text('a.txt'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cortar (mover)'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Cancelar'));
      await tester.pumpAndSettle();
      expect(find.text('Colar aqui'), findsNothing);
      expect(api.requests.where((r) => r.path == '/files/move'), isEmpty);
    });

    testWidgets('erro ao colar aparece numa SnackBar e mantém a área', (
      tester,
    ) async {
      await pump(tester);
      await tester.longPress(find.text('a.txt'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cortar (mover)'));
      await tester.pumpAndSettle();
      final ok = api.responder;
      api.responder = (r) async {
        if (r.path == '/files/move') {
          throw const ApiException(
            code: 'INVALID_DESTINATION',
            message: 'Destino inválido',
          );
        }
        return ok(r);
      };
      await tester.tap(find.text('Colar aqui'));
      await tester.pumpAndSettle();
      expect(find.text('Destino inválido'), findsOneWidget);
      expect(find.text('Colar aqui'), findsOneWidget);
    });

    testWidgets('sem seleção, Copiar e Cortar estão desativados', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.byTooltip('Selecionar'));
      await tester.pump();
      for (final icon in [Icons.copy, Icons.content_cut]) {
        final b = tester.widget<IconButton>(
          find.widgetWithIcon(IconButton, icon),
        );
        expect(b.onPressed, isNull);
      }
    });
  });

  group('Lixo', () {
    testWidgets('botão Lixo abre o ecrã do Lixo do espaço atual', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.text('Partilhado'));
      await tester.pumpAndSettle();
      await openFromMore(tester, 'Lixo');
      await tester.pumpAndSettle();
      expect(find.byType(TrashScreen), findsOneWidget);
      expect(find.text('Lixo (partilhado)'), findsOneWidget);
      expect(api.requests.last.query, {'space': 'shared'});
    });

    testWidgets('depois de apagar, a SnackBar tem "Ver Lixo"', (tester) async {
      entries = [_entry('a.txt')];
      await pump(tester);
      await tester.longPress(find.text('a.txt'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apagar "a.txt"'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Apagar'));
      await tester.pumpAndSettle();
      expect(find.text('"a.txt" foi para o Lixo'), findsOneWidget);
      await tester.tap(find.text('Ver Lixo'));
      await tester.pumpAndSettle();
      expect(find.byType(TrashScreen), findsOneWidget);
    });
  });
}

String _two(int n) => n.toString().padLeft(2, '0');
String _localDate(String iso) {
  final d = DateTime.parse(iso).toLocal();
  return '${_two(d.day)}/${_two(d.month)}/${d.year}';
}

String _localTime(String iso) {
  final d = DateTime.parse(iso).toLocal();
  return '${_two(d.hour)}:${_two(d.minute)}';
}

/// PNG de 1x1 píxel válido (para o Image.memory conseguir descodificar).
final _png1x1 = Uint8List.fromList(const [
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0x00,
  0x01,
  0x00,
  0x00,
  0x05,
  0x00,
  0x01,
  0x0D,
  0x0A,
  0x2D,
  0xB4,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
]);
