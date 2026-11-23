import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/features/files/files_screen.dart';

import '../../helpers/fake_api_client.dart';

Map<String, dynamic> _folder(String path) => {
  'name': path.split('/').last,
  'path': path,
  'type': 'folder',
  'modifiedAt': '2026-01-01T00:00:00Z',
};

Map<String, dynamic> _file(String path, int size, [String? mime]) => {
  'name': path.split('/').last,
  'path': path,
  'type': 'file',
  'size': size,
  'mimeType': mime,
  'modifiedAt': '2026-01-01T00:00:00Z',
};

const _user = User(id: 1, username: 'paulo', role: 'user');

void main() {
  late FakeApiClient api;
  late int logouts;

  /// Conteúdo por "espaço:caminho".
  late Map<String, List<Map<String, dynamic>>> tree;

  setUp(() {
    api = FakeApiClient();
    logouts = 0;
    tree = {};
    api.responder = (r) async {
      if (r.method == 'GET') {
        final key = '${r.query!['space']}:${r.query!['path']}';
        return {'entries': tree[key] ?? <Map<String, dynamic>>[]};
      }
      return {};
    };
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: FilesScreen(
          files: FilesRepository(api),
          user: _user,
          onLogout: () => logouts++,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<RecordedRequest> gets() =>
      api.requests.where((r) => r.method == 'GET').toList();

  testWidgets('mostra indicador de carregamento enquanto espera', (
    tester,
  ) async {
    final completer = Completer<Map<String, dynamic>>();
    api.responder = (_) => completer.future;
    await tester.pumpWidget(
      MaterialApp(
        home: FilesScreen(
          files: FilesRepository(api),
          user: _user,
          onLogout: () {},
        ),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    completer.complete({'entries': <dynamic>[]});
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('carrega a raiz do espaço pessoal ao abrir', (tester) async {
    await pumpScreen(tester);
    expect(gets().single.query, {'space': 'personal', 'path': ''});
    expect(find.text('Meu Cloud'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back), findsNothing);
  });

  testWidgets('mostra a lista com pastas, ficheiros e tamanhos', (
    tester,
  ) async {
    tree['personal:'] = [
      _folder('docs'),
      _file('foto.jpg', 1536, 'image/jpeg'),
      _file('video.mp4', 2 * 1024 * 1024, 'video/mp4'),
      _file('nota.txt', 10, 'text/plain'),
    ];
    await pumpScreen(tester);
    expect(find.text('docs'), findsOneWidget);
    expect(find.text('foto.jpg'), findsOneWidget);
    expect(find.text('1.5 KB'), findsOneWidget);
    expect(find.text('2.0 MB'), findsOneWidget);
    expect(find.text('10 B'), findsOneWidget);
    expect(find.byIcon(Icons.folder), findsOneWidget);
    expect(find.byIcon(Icons.image), findsOneWidget);
    expect(find.byIcon(Icons.movie), findsOneWidget);
    expect(find.byIcon(Icons.insert_drive_file), findsOneWidget);
  });

  testWidgets('mostra "Pasta vazia" quando não há entradas', (tester) async {
    await pumpScreen(tester);
    expect(find.text('Pasta vazia'), findsOneWidget);
  });

  testWidgets('mostra a mensagem da ApiException quando a lista falha', (
    tester,
  ) async {
    api.responder = (_) async =>
        throw const ApiException(code: 'X', message: 'Servidor em baixo');
    await pumpScreen(tester);
    expect(find.text('Servidor em baixo'), findsOneWidget);
  });

  testWidgets('tocar numa pasta abre-a e o título passa a ser o nome', (
    tester,
  ) async {
    tree['personal:'] = [_folder('docs')];
    tree['personal:docs'] = [_file('docs/a.txt', 1)];
    await pumpScreen(tester);

    await tester.tap(find.text('docs'));
    await tester.pumpAndSettle();

    expect(gets().last.query, {'space': 'personal', 'path': 'docs'});
    expect(find.text('a.txt'), findsOneWidget);
    expect(find.widgetWithText(AppBar, 'docs'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back), findsOneWidget);
  });

  testWidgets('tocar num ficheiro não navega', (tester) async {
    tree['personal:'] = [_file('a.txt', 1)];
    await pumpScreen(tester);
    await tester.tap(find.text('a.txt'));
    await tester.pumpAndSettle();
    expect(gets(), hasLength(1));
  });

  testWidgets('seta de voltar sobe um nível de cada vez até à raiz', (
    tester,
  ) async {
    tree['personal:'] = [_folder('a')];
    tree['personal:a'] = [_folder('a/b')];
    await pumpScreen(tester);
    await tester.tap(find.text('a'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('b'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'b'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(gets().last.query!['path'], 'a');
    expect(find.widgetWithText(AppBar, 'a'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(gets().last.query!['path'], '');
    expect(find.text('Meu Cloud'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back), findsNothing);
  });

  testWidgets('botão voltar do sistema sobe uma pasta em vez de sair', (
    tester,
  ) async {
    tree['personal:'] = [_folder('docs')];
    await pumpScreen(tester);
    await tester.tap(find.text('docs'));
    await tester.pumpAndSettle();

    final handled = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(handled, isTrue);
    expect(gets().last.query!['path'], '');
    expect(find.byType(FilesScreen), findsOneWidget);
  });

  testWidgets('mudar para Partilhado carrega a raiz do espaço partilhado', (
    tester,
  ) async {
    tree['personal:'] = [_folder('docs')];
    tree['shared:'] = [_file('comum.txt', 5)];
    await pumpScreen(tester);
    await tester.tap(find.text('docs'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Partilhado'));
    await tester.pumpAndSettle();

    expect(gets().last.query, {'space': 'shared', 'path': ''});
    expect(find.text('comum.txt'), findsOneWidget);
    expect(find.text('Meu Cloud'), findsOneWidget);
  });

  testWidgets('botão sair chama onLogout', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.byTooltip('Sair (paulo)'));
    expect(logouts, 1);
  });

  group('nova pasta', () {
    Future<void> openDialog(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Nova pasta'));
      await tester.pumpAndSettle();
    }

    testWidgets('cria a pasta com nome sem espaços e recarrega', (
      tester,
    ) async {
      await pumpScreen(tester);
      await openDialog(tester);
      await tester.enterText(find.byType(TextField), '  fotos  ');
      await tester.tap(find.text('Criar'));
      await tester.pumpAndSettle();

      final post = api.requests.singleWhere((r) => r.method == 'POST');
      expect(post.path, '/files/folders');
      expect(post.query, {'space': 'personal'});
      expect(post.data, {'path': '', 'name': 'fotos'});
      expect(gets(), hasLength(2));
    });

    testWidgets('cancelar não cria nada', (tester) async {
      await pumpScreen(tester);
      await openDialog(tester);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(api.requests.where((r) => r.method == 'POST'), isEmpty);
    });

    testWidgets('nome vazio não cria nada', (tester) async {
      await pumpScreen(tester);
      await openDialog(tester);
      await tester.enterText(find.byType(TextField), '   ');
      await tester.tap(find.text('Criar'));
      await tester.pumpAndSettle();
      expect(api.requests.where((r) => r.method == 'POST'), isEmpty);
    });

    testWidgets('erro da API aparece numa SnackBar', (tester) async {
      await pumpScreen(tester);
      api.responder = (r) async {
        if (r.method == 'POST') {
          throw const ApiException(
            code: 'ALREADY_EXISTS',
            message: 'Já existe',
          );
        }
        return {'entries': <dynamic>[]};
      };
      await openDialog(tester);
      await tester.enterText(find.byType(TextField), 'docs');
      await tester.tap(find.text('Criar'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(SnackBar, 'Já existe'), findsOneWidget);
    });
  });

  group('formatBytes', () {
    test('bytes sem casas decimais', () {
      expect(formatBytes(0), '0 B');
      expect(formatBytes(1023), '1023 B');
    });

    test('muda de unidade em 1024', () {
      expect(formatBytes(1024), '1.0 KB');
      expect(formatBytes(1536), '1.5 KB');
      expect(formatBytes(1024 * 1024), '1.0 MB');
      expect(formatBytes(1024 * 1024 * 1024), '1.0 GB');
    });

    test('TB é a maior unidade', () {
      expect(formatBytes(1024 * 1024 * 1024 * 1024), '1.0 TB');
      expect(formatBytes(2048 * 1024 * 1024 * 1024 * 1024), '2048.0 TB');
    });
  });
}
