import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/features/files/files_screen.dart';
import 'package:meu_cloud/features/files/media_viewer_screen.dart';
import 'package:meu_cloud/features/files/video_viewer_screen.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_file_picker.dart';
import '../../helpers/home_navigation.dart';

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
  late FakeFilePicker picker;
  final originalPicker = FilePickerPlatform.instance;

  /// Conteúdo por "espaço:caminho".
  late Map<String, List<Map<String, dynamic>>> tree;

  tearDown(() => FilePickerPlatform.instance = originalPicker);

  setUp(() {
    api = FakeApiClient();
    logouts = 0;
    tree = {};
    picker = FakeFilePicker();
    FilePickerPlatform.instance = picker;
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
    expect(find.text('1,5 KB'), findsOneWidget);
    expect(find.text('2,0 MB'), findsOneWidget);
    expect(find.text('10 B'), findsOneWidget);
    // A pasta da lista (a barra de navegação tem outro ícone de pasta).
    expect(
      find.descendant(
        of: find.byType(ListView),
        matching: find.byIcon(Icons.folder),
      ),
      findsOneWidget,
    );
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
    await openFromMore(tester, 'Sair (paulo)');
    expect(logouts, 1);
  });

  /// Espera (em tempo real, com um limite largo) até [done] ser verdadeiro.
  ///
  /// O ecrã usa ficheiros reais (pasta temporária), que só avançam fora do relógio falso do
  /// teste: alterna entre runAsync e pump. Esperar por uma CONDIÇÃO (e não um tempo fixo)
  /// evita falhas quando a máquina está ocupada (ex.: backend e frontend em paralelo).
  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    final deadline = DateTime.now().add(const Duration(seconds: 30));
    while (!done()) {
      if (DateTime.now().isAfter(deadline)) {
        fail('A operação não terminou a tempo');
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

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

  group('botões', () {
    testWidgets('mostra o botão flutuante Enviar com ícone de upload', (
      tester,
    ) async {
      await pumpScreen(tester);
      final fab = find.byType(FloatingActionButton);
      expect(fab, findsOneWidget);
      expect(
        find.descendant(of: fab, matching: find.text('Enviar')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: fab, matching: find.byIcon(Icons.upload)),
        findsOneWidget,
      );
    });

    testWidgets('o botão Nova pasta está na AppBar e não no FAB', (
      tester,
    ) async {
      await pumpScreen(tester);
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byTooltip('Nova pasta'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(FloatingActionButton),
          matching: find.byIcon(Icons.create_new_folder),
        ),
        findsNothing,
      );
    });

    testWidgets('não mostra barra de progresso sem envio a decorrer', (
      tester,
    ) async {
      await pumpScreen(tester);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });
  });

  group('enviar ficheiros', () {
    final tmp = Directory.systemTemp.path;
    final pathA = '$tmp${Platform.pathSeparator}a.txt';
    final pathB = '$tmp${Platform.pathSeparator}b.jpg';

    setUp(() {
      File(pathA).writeAsStringSync('aaaa');
      File(pathB).writeAsStringSync('bbbbbb');
      // Servidor de envios retomáveis: cada pedaço conclui o envio.
      final listing = api.responder;
      api.responder = (r) async {
        if (r.method == 'POST' && r.path == '/uploads') {
          return {
            'id': 'u-${(r.data! as Map)['name']}',
            'offset': 0,
            'chunkSize': 1 << 20,
          };
        }
        if (r.method == 'PATCH') {
          return {'offset': r.query!['length'], 'done': true};
        }
        return listing(r);
      };
    });

    List<RecordedRequest> creates() => api.requests
        .where((r) => r.method == 'POST' && r.path == '/uploads')
        .toList();

    /// Ler os ficheiros é I/O real, fora do relógio simulado do teste: espera-se pelo fim do
    /// envio (aparece uma SnackBar, de sucesso ou de erro) e não por um tempo fixo.
    Future<void> tapSend(WidgetTester tester) async {
      final sending = picker.result.isNotEmpty;
      await tester.tap(find.text('Enviar'));
      await waitFor(
        tester,
        () =>
            picker.calls >= 1 &&
            (!sending || find.byType(SnackBar).evaluate().isNotEmpty),
      );
    }

    testWidgets('cancelar o seletor não envia nada', (tester) async {
      await pumpScreen(tester);
      await tapSend(tester);
      expect(picker.calls, 1);
      expect(creates(), isEmpty);
      expect(gets(), hasLength(1));
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('envia os ficheiros escolhidos para o espaço e pasta atuais', (
      tester,
    ) async {
      tree['shared:'] = [_folder('docs')];
      await pumpScreen(tester);
      await tester.tap(find.text('Partilhado'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('docs'));
      await tester.pumpAndSettle();

      picker.result = [
        FakePlatformFile('a.txt', Uri.file(pathA)),
        FakePlatformFile('b.jpg', Uri.file(pathB)),
      ];
      await tapSend(tester);

      expect(creates().map((r) => r.query), [
        {'space': 'shared'},
        {'space': 'shared'},
      ]);
      expect(creates().map((r) => r.data), [
        {'path': 'docs', 'name': 'a.txt', 'size': 4},
        {'path': 'docs', 'name': 'b.jpg', 'size': 6},
      ]);
      final patches = api.requests.where((r) => r.method == 'PATCH').toList();
      expect(patches.map((r) => r.path), [
        '/uploads/u-a.txt',
        '/uploads/u-b.jpg',
      ]);
      expect(patches.map((r) => r.data), [4, 6]);
    });

    testWidgets('depois de enviar mostra SnackBar e recarrega a lista', (
      tester,
    ) async {
      await pumpScreen(tester);
      picker.result = [
        FakePlatformFile('a.txt', Uri.file(pathA)),
        FakePlatformFile('b.jpg', Uri.file(pathB)),
      ];
      await tapSend(tester);
      expect(
        find.widgetWithText(SnackBar, '2 ficheiro(s) enviado(s)'),
        findsOneWidget,
      );
      expect(gets(), hasLength(2));
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('mostra o progresso e desativa Enviar durante o envio', (
      tester,
    ) async {
      await pumpScreen(tester);
      final completer = Completer<Map<String, dynamic>>();
      final normal = api.responder;
      api.responder = (r) async {
        if (r.method == 'PATCH') return completer.future;
        return normal(r);
      };
      picker.result = [FakePlatformFile('a.txt', Uri.file(pathA))];
      await tester.tap(find.text('Enviar'));
      await waitFor(tester, () => api.lastChunkProgress != null);

      api.lastChunkProgress!(2, 4); // metade do pedaço (= metade do ficheiro)
      await tester.pump();
      expect(find.text('A enviar · 50%'), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        0.5,
      );
      expect(
        tester
            .widget<FloatingActionButton>(find.byType(FloatingActionButton))
            .onPressed,
        isNull,
      );

      completer.complete({'offset': 4, 'done': true});
      await waitFor(tester, () => find.byType(SnackBar).evaluate().isNotEmpty);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.textContaining('A enviar'), findsNothing);
    });

    testWidgets('erro da API aparece numa SnackBar e não recarrega', (
      tester,
    ) async {
      await pumpScreen(tester);
      final normal = api.responder;
      api.responder = (r) async {
        if (r.method == 'POST' && r.path == '/uploads') {
          throw const ApiException(
            code: 'QUOTA_EXCEEDED',
            message: 'Sem espaço',
          );
        }
        return normal(r);
      };
      picker.result = [FakePlatformFile('a.txt', Uri.file(pathA))];
      await tapSend(tester);
      expect(find.widgetWithText(SnackBar, 'Sem espaço'), findsOneWidget);
      expect(gets(), hasLength(1));
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('envia com o nome escolhido no seletor', (tester) async {
      await pumpScreen(tester);
      picker.result = [FakePlatformFile('a.txt', Uri.file(pathA))];
      await tapSend(tester);
      expect((creates().single.data! as Map)['name'], 'a.txt');
      expect(
        find.widgetWithText(SnackBar, '1 ficheiro(s) enviado(s)'),
        findsOneWidget,
      );
    });
  });

  group('abrir ficheiros', () {
    testWidgets('tocar numa imagem abre o visualizador com URL e headers', (
      tester,
    ) async {
      api.token = 'tok';
      tree['personal:'] = [_folder('fotos')];
      tree['personal:fotos'] = [_file('fotos/praia.jpg', 10, 'image/jpeg')];
      await pumpScreen(tester);
      await tester.tap(find.text('fotos'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('praia.jpg'));
      await tester.pumpAndSettle();

      final viewer = tester.widget<MediaViewerScreen>(
        find.byType(MediaViewerScreen),
      );
      expect(viewer.entries.single.name, 'praia.jpg');
      expect(find.text('praia.jpg'), findsOneWidget); // título
      final source = await viewer.resolve(viewer.entries.single);
      expect(source.url.path, '/api/v1/files/view');
      expect(source.url.queryParameters, {
        'space': 'personal',
        'path': 'fotos/praia.jpg',
      });
      expect(source.headers, {'Authorization': 'Bearer tok'});
      expect(gets(), hasLength(2));
    });

    testWidgets('voltar do visualizador regressa à lista', (tester) async {
      tree['personal:'] = [_file('a.png', 10, 'image/png')];
      await pumpScreen(tester);
      await tester.tap(find.text('a.png'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(MediaViewerScreen), findsNothing);
      expect(find.byType(FilesScreen), findsOneWidget);
    });

    testWidgets('tocar num vídeo abre o leitor de vídeo com url e headers', (
      tester,
    ) async {
      api.token = 'tok';
      tree['personal:'] = [_folder('filmes')];
      tree['personal:filmes'] = [_file('filmes/v.mp4', 10, 'video/mp4')];
      await pumpScreen(tester);
      await tester.tap(find.text('filmes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('v.mp4'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Ver vídeo'));
      await tester.pumpAndSettle();
      final viewer = tester.widget<VideoViewerScreen>(
        find.byType(VideoViewerScreen),
      );
      expect(viewer.title, 'v.mp4');
      expect(viewer.url.path, '/api/v1/files/view');
      expect(viewer.url.queryParameters, {
        'space': 'personal',
        'path': 'filmes/v.mp4',
      });
      expect(viewer.headers, {'Authorization': 'Bearer tok'});
      // Sem plugin nativo nos testes: o ecrã mostra o erro em vez de rebentar.
      expect(find.text('Não foi possível reproduzir o vídeo'), findsOneWidget);
    });
  });

  group('apagar', () {
    List<RecordedRequest> deletes() =>
        api.requests.where((r) => r.method == 'DELETE').toList();

    Future<void> longPress(WidgetTester tester, String name) async {
      await tester.longPress(find.text(name));
      await tester.pumpAndSettle();
    }

    testWidgets('toque longo mostra a ação Apagar com o nome', (tester) async {
      tree['personal:'] = [_file('a.txt', 1)];
      await pumpScreen(tester);
      await longPress(tester, 'a.txt');
      expect(find.text('Apagar "a.txt"'), findsOneWidget);
      expect(find.byIcon(Icons.delete_outline), findsOneWidget);
    });

    testWidgets('fechar o menu sem escolher não pede confirmação', (
      tester,
    ) async {
      tree['personal:'] = [_file('a.txt', 1)];
      await pumpScreen(tester);
      await longPress(tester, 'a.txt');
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(deletes(), isEmpty);
    });

    testWidgets('confirmação de ficheiro mostra a mensagem simples', (
      tester,
    ) async {
      tree['personal:'] = [_file('a.txt', 1)];
      await pumpScreen(tester);
      await longPress(tester, 'a.txt');
      await tester.tap(find.text('Apagar "a.txt"'));
      await tester.pumpAndSettle();
      expect(find.text('Apagar?'), findsOneWidget);
      expect(find.text('"a.txt" vai para o Lixo.'), findsOneWidget);
      expect(
        find.text('Vai para o Lixo, de onde o podes restaurar.'),
        findsOneWidget,
      );
    });

    testWidgets('pasta vazia: confirmação simples, sem aviso', (tester) async {
      tree['personal:'] = [_folder('docs')];
      await pumpScreen(tester);
      await longPress(tester, 'docs');
      await tester.tap(find.text('Apagar "docs"'));
      await tester.pumpAndSettle();
      expect(find.text('A pasta "docs" vai para o Lixo.'), findsOneWidget);
      expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
    });

    testWidgets('pasta com conteúdo: alerta com o número de itens', (
      tester,
    ) async {
      tree['personal:'] = [
        {..._folder('docs'), 'itemCount': 3},
      ];
      await pumpScreen(tester);
      await longPress(tester, 'docs');
      await tester.tap(find.text('Apagar "docs"'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
      expect(
        find.text(
          'A pasta "docs" tem 3 item(s) dentro. Tudo o que tem dentro '
          'também vai para o Lixo.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('toque longo numa pasta não a abre', (tester) async {
      tree['personal:'] = [_folder('docs')];
      await pumpScreen(tester);
      await longPress(tester, 'docs');
      expect(gets(), hasLength(1));
    });

    testWidgets('Cancelar não apaga nem recarrega', (tester) async {
      tree['personal:'] = [_file('a.txt', 1)];
      await pumpScreen(tester);
      await longPress(tester, 'a.txt');
      await tester.tap(find.text('Apagar "a.txt"'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(deletes(), isEmpty);
      expect(gets(), hasLength(1));
    });

    testWidgets('Apagar chama DELETE com espaço e caminho e recarrega', (
      tester,
    ) async {
      tree['shared:'] = [_folder('docs')];
      tree['shared:docs'] = [_file('docs/a.txt', 1)];
      await pumpScreen(tester);
      await tester.tap(find.text('Partilhado'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('docs'));
      await tester.pumpAndSettle();
      final before = gets().length;

      await longPress(tester, 'a.txt');
      await tester.tap(find.text('Apagar "a.txt"'));
      await tester.pumpAndSettle();
      tree['shared:docs'] = [];
      await tester.tap(find.widgetWithText(FilledButton, 'Apagar'));
      await tester.pumpAndSettle();

      final d = deletes().single;
      expect(d.path, '/files');
      expect(d.query, {'space': 'shared', 'path': 'docs/a.txt'});
      expect(gets(), hasLength(before + 1));
      expect(gets().last.query, {'space': 'shared', 'path': 'docs'});
      expect(find.text('a.txt'), findsNothing);
      expect(find.text('Pasta vazia'), findsOneWidget);
    });

    testWidgets('erro da API ao apagar aparece numa SnackBar', (tester) async {
      tree['personal:'] = [_file('a.txt', 1)];
      await pumpScreen(tester);
      api.responder = (r) async {
        if (r.method == 'DELETE') {
          throw const ApiException(code: 'NOT_FOUND', message: 'Não existe');
        }
        return {
          'entries': [_file('a.txt', 1)],
        };
      };
      await longPress(tester, 'a.txt');
      await tester.tap(find.text('Apagar "a.txt"'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Apagar'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(SnackBar, 'Não existe'), findsOneWidget);
      expect(gets(), hasLength(1));
      expect(find.text('a.txt'), findsOneWidget);
    });
  });

  // Auxiliares das descargas (usados em mais do que um grupo).
  List<RecordedRequest> downloads() =>
      api.requests.where((r) => r.method == 'DOWNLOAD').toList();

  /// A pasta temporária do último download (o ecrã apaga-a no fim, sucesso ou erro).
  Directory? lastTempDir() {
    final saved = downloads().lastOrNull?.data;
    return saved is String ? File(saved).parent : null;
  }

  /// Descarga acabada: o pedido foi feito e a pasta temporária já foi apagada.
  bool downloadFinished() {
    final dir = lastTempDir();
    return dir != null && !dir.existsSync();
  }

  Future<void> settleIo(WidgetTester tester) =>
      waitFor(tester, downloadFinished);

  Future<void> tapDownload(WidgetTester tester, String name) async {
    await tester.longPress(find.text(name));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Descarregar "$name"'));
    await tester.pumpAndSettle();
    await settleIo(tester);
  }

  group('descarregar', () {
    testWidgets('toque longo num ficheiro mostra Descarregar e Apagar', (
      tester,
    ) async {
      tree['personal:'] = [_file('a.txt', 1)];
      await pumpScreen(tester);
      await tester.longPress(find.text('a.txt'));
      await tester.pumpAndSettle();
      expect(find.text('Descarregar "a.txt"'), findsOneWidget);
      expect(find.byIcon(Icons.download), findsOneWidget);
      expect(find.text('Apagar "a.txt"'), findsOneWidget);
    });

    testWidgets('toque longo numa pasta não mostra Descarregar', (
      tester,
    ) async {
      tree['personal:'] = [_folder('docs')];
      await pumpScreen(tester);
      await tester.longPress(find.text('docs'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Descarregar "'), findsNothing);
      expect(find.text('Apagar "docs"'), findsOneWidget);
    });

    testWidgets('descarrega do espaço e caminho certos e abre Guardar como', (
      tester,
    ) async {
      tree['shared:docs'] = [_file('docs/a.pdf', 3, 'application/pdf')];
      tree['shared:'] = [_folder('docs')];
      api.downloadBytes = [9, 8, 7];
      await pumpScreen(tester);
      await tester.tap(find.text('Partilhado'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('docs'));
      await tester.pumpAndSettle();
      await tapDownload(tester, 'a.pdf');

      final r = downloads().single;
      expect(r.path, '/files/download');
      expect(r.query, {'space': 'shared', 'path': 'docs/a.pdf'});
      expect(picker.saveCalls, 1);
      expect(picker.savedFileName, 'a.pdf');
      expect(picker.savedBytes, [9, 8, 7]);
      expect(picker.savedMimeType, 'application/pdf');
    });

    testWidgets('pasta: "Descarregar em ZIP" guarda <pasta>.zip', (
      tester,
    ) async {
      tree['personal:'] = [_folder('docs')];
      api.downloadBytes = [80, 75];
      await pumpScreen(tester);
      await tester.longPress(find.text('docs'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Descarregar em ZIP'));
      await tester.pumpAndSettle();
      await settleIo(tester);

      final r = downloads().single;
      expect(r.path, '/files/zip');
      expect(r.query, {
        'space': 'personal',
        'paths': ['docs'],
      });
      expect(picker.savedFileName, 'docs.zip');
      expect(picker.savedMimeType, 'application/zip');
      expect(picker.savedBytes, [80, 75]);
    });

    testWidgets('seleção: "Descarregar (ZIP)" junta tudo em meu-cloud.zip', (
      tester,
    ) async {
      tree['personal:'] = [_folder('docs'), _file('a.txt', 1)];
      await pumpScreen(tester);
      await tester.tap(find.byTooltip('Selecionar'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Selecionar tudo'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Descarregar (ZIP)'));
      await tester.pumpAndSettle();
      await settleIo(tester);
      expect(downloads().single.query?['paths'], ['docs', 'a.txt']);
      expect(picker.savedFileName, 'meu-cloud.zip');
    });

    testWidgets('sem mimeType usa application/octet-stream', (tester) async {
      tree['personal:'] = [_file('a.bin', 3)];
      await pumpScreen(tester);
      await tapDownload(tester, 'a.bin');
      expect(picker.savedMimeType, 'application/octet-stream');
    });

    testWidgets('depois de guardar mostra SnackBar com o nome', (tester) async {
      tree['personal:'] = [_file('a.txt', 3)];
      picker.saveResult = Uri.parse('content://downloads/a.txt');
      await pumpScreen(tester);
      await tapDownload(tester, 'a.txt');
      expect(find.widgetWithText(SnackBar, '"a.txt" guardado'), findsOneWidget);
    });

    testWidgets('cancelar o Guardar como não mostra SnackBar', (tester) async {
      tree['personal:'] = [_file('a.txt', 3)];
      picker.saveResult = null;
      await pumpScreen(tester);
      await tapDownload(tester, 'a.txt');
      expect(picker.saveCalls, 1);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('apaga o ficheiro temporário no fim', (tester) async {
      tree['personal:'] = [_file('a.txt', 3)];
      await pumpScreen(tester);
      await tapDownload(tester, 'a.txt');
      final savePath = downloads().single.data! as String;
      final exists = await tester.runAsync(
        () => File(savePath).parent.exists(),
      );
      expect(exists, isFalse);
    });

    testWidgets('ficheiro com mais de 300 MB mostra erro e não descarrega', (
      tester,
    ) async {
      tree['personal:'] = [_file('filme.mkv', 300 * 1024 * 1024 + 1)];
      await pumpScreen(tester);
      // Recusado antes de qualquer pedido ou ficheiro: não há nada em tempo real a esperar.
      await tester.longPress(find.text('filme.mkv'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Descarregar "filme.mkv"'));
      await tester.pumpAndSettle();
      expect(downloads(), isEmpty);
      expect(picker.saveCalls, 0);
      expect(
        find.widgetWithText(
          SnackBar,
          'Ficheiro demasiado grande para guardar no telemóvel (máx. 300 MB, por agora).',
        ),
        findsOneWidget,
      );
    });

    testWidgets('ficheiro com exatamente 300 MB é descarregado', (
      tester,
    ) async {
      tree['personal:'] = [_file('filme.mkv', 300 * 1024 * 1024)];
      await pumpScreen(tester);
      await tapDownload(tester, 'filme.mkv');
      expect(downloads(), hasLength(1));
    });

    testWidgets('erro da API aparece numa SnackBar e não abre Guardar como', (
      tester,
    ) async {
      tree['personal:'] = [_file('a.txt', 3)];
      await pumpScreen(tester);
      api.responder = (r) async {
        if (r.method == 'DOWNLOAD') {
          throw const ApiException(code: 'NOT_FOUND', message: 'Não existe');
        }
        return {'entries': <dynamic>[]};
      };
      await tapDownload(tester, 'a.txt');
      // A pasta temporária pode ser apagada antes de a SnackBar aparecer:
      // espera pela própria mensagem para o teste não depender da ordem.
      await waitFor(
        tester,
        () => find.widgetWithText(SnackBar, 'Não existe').evaluate().isNotEmpty,
      );
      expect(find.widgetWithText(SnackBar, 'Não existe'), findsOneWidget);
      expect(picker.saveCalls, 0);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('mostra a barra de progresso durante a transferência', (
      tester,
    ) async {
      tree['personal:'] = [_file('a.txt', 3)];
      await pumpScreen(tester);
      final completer = Completer<Map<String, dynamic>>();
      final listResponder = api.responder;
      api.responder = (r) =>
          r.method == 'DOWNLOAD' ? completer.future : listResponder(r);
      await tester.longPress(find.text('a.txt'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Descarregar "a.txt"'));
      await tester.pumpAndSettle();
      await waitFor(tester, () => downloads().isNotEmpty);

      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      api.lastDownloadProgress!(50, 100);
      await tester.pump();
      expect(find.text('A descarregar · 50%'), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        0.5,
      );

      completer.complete({});
      await settleIo(tester);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });
  });

  group('botão Mais ações', () {
    testWidgets('cada linha tem o botão Mais ações', (tester) async {
      tree['personal:'] = [_folder('docs'), _file('a.txt', 1)];
      await pumpScreen(tester);
      expect(find.byTooltip('Mais ações'), findsNWidgets(2));
    });

    testWidgets('num ficheiro abre o menu com Descarregar e Apagar', (
      tester,
    ) async {
      tree['personal:'] = [_file('a.txt', 1)];
      await pumpScreen(tester);
      await tester.tap(find.byTooltip('Mais ações'));
      await tester.pumpAndSettle();
      expect(find.text('Descarregar "a.txt"'), findsOneWidget);
      expect(find.text('Apagar "a.txt"'), findsOneWidget);
    });

    testWidgets('numa pasta abre o menu sem a abrir', (tester) async {
      tree['personal:'] = [_folder('docs')];
      await pumpScreen(tester);
      await tester.tap(find.byTooltip('Mais ações'));
      await tester.pumpAndSettle();
      expect(find.text('Apagar "docs"'), findsOneWidget);
      expect(find.textContaining('Descarregar "'), findsNothing);
      expect(gets(), hasLength(1));
    });
  });

  group('caminho móvel (sem links assinados)', () {
    List<RecordedRequest> links() =>
        api.requests.where((r) => r.path == '/files/link').toList();

    testWidgets('abrir uma imagem não pede link assinado nem usa access', (
      tester,
    ) async {
      api.token = 'tok';
      tree['personal:'] = [_file('a.png', 10, 'image/png')];
      await pumpScreen(tester);
      await tester.tap(find.text('a.png'));
      await tester.pumpAndSettle();
      final viewer = tester.widget<MediaViewerScreen>(
        find.byType(MediaViewerScreen),
      );
      final source = await viewer.resolve(viewer.entries.single);
      expect(source.url.queryParameters.containsKey('access'), isFalse);
      expect(source.headers, {'Authorization': 'Bearer tok'});
      expect(links(), isEmpty);
    });

    testWidgets(
      'tocar num ficheiro que não se consegue mostrar não abre nada',
      (tester) async {
        tree['personal:'] = [_file('a.zip', 10, 'application/zip')];
        await pumpScreen(tester);
        await tester.tap(find.text('a.zip'));
        await tester.pumpAndSettle();
        expect(find.byType(MediaViewerScreen), findsNothing);
        expect(links(), isEmpty);
      },
    );

    testWidgets('descarregar não pede link assinado', (tester) async {
      tree['personal:'] = [_file('a.txt', 3)];
      await pumpScreen(tester);
      await tapDownload(tester, 'a.txt');
      expect(api.requests.where((r) => r.method == 'DOWNLOAD'), hasLength(1));
      expect(links(), isEmpty);
    });
  });
}
