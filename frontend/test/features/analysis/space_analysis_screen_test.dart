import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/core/format/format.dart';
import 'package:meu_cloud/features/analysis/space_analysis_screen.dart';
import 'package:meu_cloud/features/files/file_entry.dart';
import 'package:meu_cloud/features/files/files_repository.dart';

import '../../helpers/analysis_json.dart';
import '../../helpers/fake_api_client.dart';

const _poll = Duration(milliseconds: 50);

void main() {
  late FakeApiClient api;

  /// State the "server" returns for `GET /analysis` (and `POST /analysis`, see [startsAs]).
  late Map<String, dynamic> status;
  late Map<String, dynamic> startsAs;
  late Map<String, List<Map<String, dynamic>>> folders;

  Map<String, dynamic> analysisResult() => analysisResultJson(
    totalBytes: 3000,
    totalFiles: 4,
    largest: [
      analyzedFileJson('fotos/grande.jpg', 1500),
      analyzedFileJson('docs/medio.pdf', 800),
    ],
    oldest: [
      analyzedFileJson(
        'docs/velho.txt',
        10,
        modifiedAt: '2020-02-03T10:00:00.000Z',
      ),
    ],
    duplicates: [
      duplicateGroupJson(100, [
        analyzedFileJson(
          'original.txt',
          100,
          modifiedAt: '2020-01-01T10:00:00.000Z',
        ),
        analyzedFileJson(
          'copia/c2.txt',
          100,
          modifiedAt: '2021-01-01T10:00:00.000Z',
        ),
        analyzedFileJson(
          'copia/c3.txt',
          100,
          modifiedAt: '2022-01-01T10:00:00.000Z',
        ),
      ]),
      duplicateGroupJson(50, [
        analyzedFileJson('a.txt', 50, modifiedAt: '2020-06-01T10:00:00.000Z'),
        analyzedFileJson('b.txt', 50, modifiedAt: '2021-06-01T10:00:00.000Z'),
      ]),
    ],
  );

  setUp(() {
    api = FakeApiClient();
    status = analysisStatusJson('done', result: analysisResult());
    startsAs = analysisStatusJson('scanning');
    folders = {
      '': [
        {'path': 'fotos', 'bytes': 2000, 'files': 2},
        {'path': 'docs', 'bytes': 1000, 'files': 2},
      ],
      'fotos': [
        {'path': 'fotos/2024', 'bytes': 1500, 'files': 1},
      ],
      'fotos/2024': <Map<String, dynamic>>[],
    };
    api.responder = (r) async {
      if (r.path == '/analysis' && r.method == 'GET') return status;
      if (r.path == '/analysis' && r.method == 'POST') {
        status = startsAs;
        return startsAs;
      }
      if (r.path == '/analysis/folders') {
        return {'folders': folders[r.query!['path']] ?? <dynamic>[]};
      }
      return {};
    };
  });

  Future<void> pumpScreen(
    WidgetTester tester, {
    Space space = Space.personal,
    bool permanentDelete = false,
    bool readOnly = false,
    FilesRepository? files,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SpaceAnalysisScreen(
          files: files ?? FilesRepository(api),
          space: space,
          permanentDelete: permanentDelete,
          readOnly: readOnly,
          pollEvery: _poll,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Opens the screen without pumpAndSettle: the indeterminate bar animates forever.

  Future<void> pumpScreenKeepingPolling(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SpaceAnalysisScreen(
          files: FilesRepository(api),
          space: Space.personal,
          pollEvery: _poll,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
  }

  /// Closes the screen (cancels the periodic request timer).
  Future<void> unmount(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox());

  Future<void> openTab(WidgetTester tester, String name) async {
    await tester.tap(find.widgetWithText(Tab, name));
    await tester.pumpAndSettle();
  }

  List<RecordedRequest> where(String method, String path) =>
      api.requests.where((r) => r.method == method && r.path == path).toList();

  group('arranque', () {
    testWidgets('mostra um indicador enquanto espera pela resposta', (
      tester,
    ) async {
      api.responder = (_) => Future.any([]);
      await tester.pumpWidget(
        MaterialApp(
          home: SpaceAnalysisScreen(
            files: FilesRepository(api),
            space: Space.personal,
            pollEvery: _poll,
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('se nunca foi analisado (idle), começa sozinha com POST', (
      tester,
    ) async {
      status = analysisStatusJson('idle');
      await pumpScreenKeepingPolling(tester);
      expect(where('GET', '/analysis'), hasLength(greaterThanOrEqualTo(1)));
      expect(where('POST', '/analysis'), hasLength(1));
      expect(find.text('A ver os ficheiros…'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('se já está concluída, não volta a começar', (tester) async {
      await pumpScreen(tester);
      expect(where('POST', '/analysis'), isEmpty);
      expect(find.text('Resumo'), findsOneWidget);
    });

    testWidgets('se já está a correr, não faz POST e mostra o progresso', (
      tester,
    ) async {
      status = analysisStatusJson('scanning', scannedFiles: 5);
      await pumpScreenKeepingPolling(tester);
      expect(where('POST', '/analysis'), isEmpty);
      expect(find.text('5 ficheiros vistos'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('pede o estado com o espaço certo', (tester) async {
      await pumpScreen(tester, space: Space.shared);
      expect(where('GET', '/analysis').first.query, {'space': 'shared'});
    });

    testWidgets('usa o repositório da pasta partilhada (share)', (
      tester,
    ) async {
      await pumpScreen(tester, files: FilesRepository(api).forShare(7));
      expect(where('GET', '/analysis').first.query, {
        'space': 'personal',
        'share': '7',
      });
      expect(where('GET', '/analysis/folders').first.query?['share'], '7');
    });

    testWidgets('erro ao carregar mostra a mensagem', (tester) async {
      api.responder = (_) async => throw const ApiException(
        code: 'SHARE_NOT_FOUND',
        message: 'Pasta não encontrada',
        statusCode: 404,
      );
      await pumpScreen(tester);
      expect(find.text('Pasta não encontrada'), findsOneWidget);
    });
  });

  group('progresso', () {
    testWidgets('scanning mostra "A ver os ficheiros" e a contagem', (
      tester,
    ) async {
      status = analysisStatusJson('scanning', scannedFiles: 120);
      await pumpScreenKeepingPolling(tester);
      expect(find.text('A ver os ficheiros…'), findsOneWidget);
      expect(find.text('120 ficheiros vistos'), findsOneWidget);
      expect(find.text('Resumo'), findsNothing);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, isNull);
      await unmount(tester);
    });

    testWidgets('hashing mostra "A procurar ficheiros iguais" e a barra', (
      tester,
    ) async {
      status = analysisStatusJson(
        'hashing',
        scannedFiles: 10,
        hashedBytes: 25,
        bytesToHash: 100,
      );
      await pumpScreenKeepingPolling(tester);
      expect(find.text('A procurar ficheiros iguais…'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, 0.25);
      await unmount(tester);
    });

    testWidgets('hashing com 0 bytes por ler fica indeterminado', (
      tester,
    ) async {
      status = analysisStatusJson('hashing');
      await pumpScreenKeepingPolling(tester);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, isNull);
      await unmount(tester);
    });

    testWidgets('o botão "Analisar outra vez" está desativado a correr', (
      tester,
    ) async {
      status = analysisStatusJson('scanning');
      await pumpScreenKeepingPolling(tester);
      final button = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.refresh),
      );
      expect(button.onPressed, isNull);
      await unmount(tester);
    });

    testWidgets('vai perguntando e passa ao resultado quando acaba', (
      tester,
    ) async {
      status = analysisStatusJson('scanning', scannedFiles: 1);
      await pumpScreenKeepingPolling(tester);
      expect(find.text('Resumo'), findsNothing);
      final before = where('GET', '/analysis').length;

      status = analysisStatusJson('done', result: analysisResult());
      await tester.pump(_poll);
      await tester.pumpAndSettle();

      expect(where('GET', '/analysis').length, greaterThan(before));
      expect(find.text('Resumo'), findsOneWidget);
      expect(find.text('Duplicados'), findsOneWidget);
      // Folders are only requested once it finishes.
      expect(where('GET', '/analysis/folders'), hasLength(1));
      await unmount(tester);
    });

    testWidgets('para de perguntar depois de terminar', (tester) async {
      status = analysisStatusJson('scanning');
      await pumpScreenKeepingPolling(tester);
      status = analysisStatusJson('done', result: analysisResult());
      await tester.pump(_poll);
      await tester.pumpAndSettle();
      final count = where('GET', '/analysis').length;
      await tester.pump(_poll * 5);
      expect(where('GET', '/analysis'), hasLength(count));
    });

    testWidgets('um erro a meio mostra a mensagem e para de perguntar', (
      tester,
    ) async {
      status = analysisStatusJson('scanning');
      await pumpScreenKeepingPolling(tester);
      api.responder = (_) async => throw const ApiException(
        code: 'X',
        message: 'Sem ligação',
        statusCode: 503,
      );
      await tester.pump(_poll);
      await tester.pump();
      final count = api.requests.length;
      await tester.pump(_poll * 5);
      expect(api.requests, hasLength(count));
      await unmount(tester);
    });

    testWidgets('um erro a meio mostra a mensagem ao utilizador', (
      tester,
    ) async {
      status = analysisStatusJson('scanning');
      await pumpScreenKeepingPolling(tester);
      api.responder = (_) async => throw const ApiException(
        code: 'X',
        message: 'Sem ligação',
        statusCode: 503,
      );
      await tester.pump(_poll);
      await tester.pump();
      expect(find.text('Sem ligação'), findsOneWidget);
      await unmount(tester);
    });
  });

  group('falha', () {
    testWidgets('mostra "A análise falhou" com a mensagem', (tester) async {
      status = analysisStatusJson('failed', error: 'disco avariado');
      await pumpScreen(tester);
      expect(find.text('A análise falhou: disco avariado'), findsOneWidget);
      expect(find.text('Resumo'), findsNothing);
    });

    testWidgets('depois de falhar pode analisar outra vez', (tester) async {
      status = analysisStatusJson('failed', error: 'disco avariado');
      await pumpScreen(tester);
      status = analysisStatusJson('done', result: analysisResult());
      startsAs = status;
      await tester.tap(find.byTooltip('Analisar outra vez'));
      await tester.pumpAndSettle();
      expect(where('POST', '/analysis'), hasLength(1));
      expect(find.text('Resumo'), findsOneWidget);
    });
  });

  group('separador Resumo', () {
    testWidgets('mostra total, poupança e tipos', (tester) async {
      await pumpScreen(tester);
      expect(find.text('${formatBytes(3000)} em 4 ficheiros'), findsOneWidget);
      expect(
        find.text(
          'Podes libertar ${formatBytes(200 + 50)} apagando cópias repetidas.',
        ),
        findsOneWidget,
      );
      expect(find.text('Fotos e imagens'), findsOneWidget);
      expect(
        find.text('${formatBytes(2000)} · 2 ficheiro(s)'),
        findsNWidgets(2), // images and the "fotos" folder
      );
      expect(find.text('Documentos'), findsOneWidget);
    });

    testWidgets('não mostra tipos sem ficheiros', (tester) async {
      await pumpScreen(tester);
      expect(find.text('Vídeos'), findsNothing);
      expect(find.text('Música e áudio'), findsNothing);
      expect(find.text('Outros'), findsNothing);
    });

    testWidgets('sem duplicados não mostra a poupança', (tester) async {
      status = analysisStatusJson(
        'done',
        result: analysisResultJson(duplicates: []),
      );
      await pumpScreen(tester);
      expect(find.textContaining('Podes libertar'), findsNothing);
    });

    testWidgets('lista as pastas da raiz', (tester) async {
      await pumpScreen(tester);
      expect(find.text('O que ocupa mais'), findsOneWidget);
      expect(find.text('fotos'), findsOneWidget);
      expect(find.text('docs'), findsOneWidget);
      expect(find.text('Pasta acima'), findsNothing);
      expect(where('GET', '/analysis/folders').single.query?['path'], '');
    });

    testWidgets('sem subpastas diz que não há', (tester) async {
      folders[''] = [];
      await pumpScreen(tester);
      expect(find.text('Não há subpastas aqui.'), findsOneWidget);
    });

    testWidgets('entrar numa pasta pede as suas subpastas', (tester) async {
      await pumpScreen(tester);
      await tester.tap(find.text('fotos'));
      await tester.pumpAndSettle();
      expect(where('GET', '/analysis/folders').last.query?['path'], 'fotos');
      expect(find.text('O que ocupa mais em fotos'), findsOneWidget);
      expect(find.text('2024'), findsOneWidget);
      expect(find.text('docs'), findsNothing);
      expect(find.text('Pasta acima'), findsOneWidget);
    });

    testWidgets('"Pasta acima" volta à pasta anterior', (tester) async {
      await pumpScreen(tester);
      await tester.tap(find.text('fotos'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2024'));
      await tester.pumpAndSettle();
      expect(find.text('O que ocupa mais em fotos/2024'), findsOneWidget);
      expect(find.text('Não há subpastas aqui.'), findsOneWidget);

      await tester.tap(find.text('Pasta acima'));
      await tester.pumpAndSettle();
      expect(where('GET', '/analysis/folders').last.query?['path'], 'fotos');
      expect(find.text('O que ocupa mais em fotos'), findsOneWidget);

      await tester.tap(find.text('Pasta acima'));
      await tester.pumpAndSettle();
      expect(where('GET', '/analysis/folders').last.query?['path'], '');
      expect(find.text('O que ocupa mais'), findsOneWidget);
      expect(find.text('docs'), findsOneWidget);
      expect(find.text('Pasta acima'), findsNothing);
    });

    testWidgets('erro a pedir as pastas mostra a mensagem', (tester) async {
      api.responder = (r) async {
        if (r.path == '/analysis/folders') {
          throw const ApiException(
            code: 'X',
            message: 'Pastas indisponíveis',
            statusCode: 500,
          );
        }
        return status;
      };
      await pumpScreenKeepingPolling(tester);
      await tester.pump(const Duration(milliseconds: 10));
      expect(find.text('Pastas indisponíveis'), findsOneWidget);
      await unmount(tester);
    });
  });

  group('separadores Maiores e Mais antigos', () {
    testWidgets('Maiores lista os ficheiros com pasta e tamanho', (
      tester,
    ) async {
      await pumpScreen(tester);
      await openTab(tester, 'Maiores');
      expect(find.text('grande.jpg'), findsOneWidget);
      expect(find.text('fotos · ${formatBytes(1500)}'), findsOneWidget);
      expect(find.text('medio.pdf'), findsOneWidget);
    });

    testWidgets('Mais antigos mostra também a data', (tester) async {
      await pumpScreen(tester);
      await openTab(tester, 'Mais antigos');
      expect(find.text('velho.txt'), findsOneWidget);
      expect(find.textContaining('/2020'), findsOneWidget);
    });

    testWidgets('lista vazia diz que não há ficheiros', (tester) async {
      status = analysisStatusJson(
        'done',
        result: analysisResultJson(largest: [], oldest: []),
      );
      await pumpScreen(tester);
      await openTab(tester, 'Maiores');
      expect(find.text('Não há ficheiros.'), findsOneWidget);
    });

    testWidgets('apagar um ficheiro confirma e chama POST /files/trash', (
      tester,
    ) async {
      await pumpScreen(tester);
      await openTab(tester, 'Maiores');
      await tester.tap(find.byTooltip('Apagar').first);
      await tester.pumpAndSettle();
      expect(find.text('Apagar 1 ficheiro(s)?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Apagar'));
      await tester.pumpAndSettle();
      final r = where('POST', '/files/trash').single;
      expect(r.data, {
        'paths': ['fotos/grande.jpg'],
      });
      expect(find.text('grande.jpg'), findsNothing);
      expect(find.text('medio.pdf'), findsOneWidget);
    });

    testWidgets('cancelar o diálogo não apaga nada', (tester) async {
      await pumpScreen(tester);
      await openTab(tester, 'Maiores');
      await tester.tap(find.byTooltip('Apagar').first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Cancelar'));
      await tester.pumpAndSettle();
      expect(where('POST', '/files/trash'), isEmpty);
      expect(find.text('grande.jpg'), findsOneWidget);
    });

    testWidgets('readOnly esconde os botões de apagar', (tester) async {
      await pumpScreen(tester, readOnly: true);
      await openTab(tester, 'Maiores');
      expect(find.text('grande.jpg'), findsOneWidget);
      expect(find.byTooltip('Apagar'), findsNothing);
    });
  });

  group('separador Duplicados', () {
    testWidgets('sem duplicados mostra a mensagem', (tester) async {
      status = analysisStatusJson(
        'done',
        result: analysisResultJson(duplicates: []),
      );
      await pumpScreen(tester);
      await openTab(tester, 'Duplicados');
      expect(
        find.textContaining('Não há ficheiros repetidos.'),
        findsOneWidget,
      );
      expect(find.textContaining('Manter'), findsNothing);
    });

    testWidgets('mostra grupos, explicação e botões', (tester) async {
      await pumpScreen(tester);
      await openTab(tester, 'Duplicados');
      expect(
        find.textContaining('2 ficheiros têm cópias iguais'),
        findsOneWidget,
      );
      expect(find.text('3 cópias de ${formatBytes(100)}'), findsOneWidget);
      expect(find.text('2 cópias de ${formatBytes(50)}'), findsOneWidget);
      expect(find.text('Libertas ${formatBytes(200)}'), findsOneWidget);
      expect(
        find.text('Manter só o mais antigo de cada (3 cópias a apagar)'),
        findsOneWidget,
      );
      expect(find.text('Manter o mais antigo'), findsNWidgets(2));
      expect(find.text('original.txt'), findsOneWidget);
      expect(find.textContaining('mais antigo · '), findsNWidgets(2));
    });

    testWidgets('"Manter o mais antigo" de um grupo apaga as outras cópias', (
      tester,
    ) async {
      await pumpScreen(tester);
      await openTab(tester, 'Duplicados');
      await tester.tap(find.text('Manter o mais antigo').first);
      await tester.pumpAndSettle();
      expect(find.text('Apagar 2 ficheiro(s)?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Apagar'));
      await tester.pumpAndSettle();

      final r = where('POST', '/files/trash').single;
      expect(r.data, {
        'paths': ['copia/c2.txt', 'copia/c3.txt'],
      });
      expect(r.query, {'space': 'personal'});
      // The group disappears; the other one stays and the explanation updates.
      expect(find.text('3 cópias de ${formatBytes(100)}'), findsNothing);
      expect(find.text('2 cópias de ${formatBytes(50)}'), findsOneWidget);
      expect(
        find.textContaining('1 ficheiros têm cópias iguais'),
        findsOneWidget,
      );
      expect(find.text('2 itens foram para o Lixo'), findsOneWidget);
    });

    testWidgets('o botão de todos apaga as cópias de todos os grupos', (
      tester,
    ) async {
      await pumpScreen(tester);
      await openTab(tester, 'Duplicados');
      await tester.tap(find.textContaining('Manter só o mais antigo de cada'));
      await tester.pumpAndSettle();
      expect(find.text('Apagar 3 ficheiro(s)?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Apagar'));
      await tester.pumpAndSettle();

      final r = where('POST', '/files/trash').single;
      expect(r.data, {
        'paths': ['copia/c2.txt', 'copia/c3.txt', 'b.txt'],
      });
      expect(
        find.textContaining('Não há ficheiros repetidos.'),
        findsOneWidget,
      );
    });

    testWidgets('apagar uma só cópia deixa o resto do grupo', (tester) async {
      await pumpScreen(tester);
      await openTab(tester, 'Duplicados');
      // First delete button of a copy (the "original" one also exists).
      await tester.tap(find.byTooltip('Apagar').at(1));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Apagar'));
      await tester.pumpAndSettle();
      expect(where('POST', '/files/trash').single.data, {
        'paths': ['copia/c2.txt'],
      });
      expect(find.text('2 cópias de ${formatBytes(100)}'), findsOneWidget);
    });

    testWidgets('apagar tira os ficheiros das listas de Maiores', (
      tester,
    ) async {
      status = analysisStatusJson(
        'done',
        result: analysisResultJson(
          largest: [
            analyzedFileJson('original.txt', 100),
            analyzedFileJson('copia/c2.txt', 100),
          ],
          duplicates: [
            duplicateGroupJson(100, [
              analyzedFileJson('original.txt', 100),
              analyzedFileJson('copia/c2.txt', 100),
            ]),
          ],
        ),
      );
      await pumpScreen(tester);
      await openTab(tester, 'Duplicados');
      await tester.tap(find.text('Manter o mais antigo'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Apagar'));
      await tester.pumpAndSettle();
      await openTab(tester, 'Maiores');
      expect(find.text('original.txt'), findsOneWidget);
      expect(find.text('c2.txt'), findsNothing);
    });

    testWidgets('o diálogo diz que vai para o Lixo', (tester) async {
      await pumpScreen(tester);
      await openTab(tester, 'Duplicados');
      await tester.tap(find.text('Manter o mais antigo').first);
      await tester.pumpAndSettle();
      expect(
        find.text('Vai para o Lixo, de onde o podes restaurar.'),
        findsOneWidget,
      );
    });

    testWidgets('com permanentDelete o diálogo avisa que é definitivo', (
      tester,
    ) async {
      await pumpScreen(tester, permanentDelete: true);
      await openTab(tester, 'Duplicados');
      await tester.tap(find.text('Manter o mais antigo').first);
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Esta pasta está num disco do servidor: apagar é definitivo, não vai para o Lixo.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Vai para o Lixo, de onde o podes restaurar.'),
        findsNothing,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Apagar'));
      await tester.pumpAndSettle();
      expect(find.text('2 itens apagados de vez'), findsOneWidget);
    });

    testWidgets('readOnly esconde todos os botões de apagar', (tester) async {
      await pumpScreen(tester, readOnly: true);
      await openTab(tester, 'Duplicados');
      expect(find.text('3 cópias de ${formatBytes(100)}'), findsOneWidget);
      expect(find.text('Manter o mais antigo'), findsNothing);
      expect(find.textContaining('Manter só o mais antigo'), findsNothing);
      expect(find.byTooltip('Apagar'), findsNothing);
    });

    testWidgets('erro ao apagar não tira as cópias da lista', (tester) async {
      api.responder = (r) async {
        if (r.path == '/files/trash') {
          throw const ApiException(
            code: 'FORBIDDEN',
            message: 'Sem permissão',
            statusCode: 403,
          );
        }
        if (r.path == '/analysis/folders') return {'folders': <dynamic>[]};
        return status;
      };
      await pumpScreen(tester);
      await openTab(tester, 'Duplicados');
      await tester.tap(find.text('Manter o mais antigo').first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Apagar'));
      await tester.pumpAndSettle();
      expect(find.text('3 cópias de ${formatBytes(100)}'), findsOneWidget);
      expect(find.textContaining('foram para o Lixo'), findsNothing);
    });
  });

  group('Analisar outra vez', () {
    testWidgets('faz POST, mostra o progresso e depois o novo resultado', (
      tester,
    ) async {
      await pumpScreen(tester);
      await tester.tap(find.byTooltip('Analisar outra vez'));
      await tester.pump();
      await tester.pump();
      expect(where('POST', '/analysis'), hasLength(1));
      expect(find.text('A ver os ficheiros…'), findsOneWidget);

      status = analysisStatusJson(
        'done',
        result: analysisResultJson(totalBytes: 5000, totalFiles: 9),
      );
      await tester.pump(_poll);
      await tester.pumpAndSettle();
      expect(find.text('${formatBytes(5000)} em 9 ficheiros'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('volta a mostrar as cópias já apagadas se a lista é nova', (
      tester,
    ) async {
      await pumpScreen(tester);
      await openTab(tester, 'Duplicados');
      await tester.tap(find.text('Manter o mais antigo').first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Apagar'));
      await tester.pumpAndSettle();
      expect(find.text('3 cópias de ${formatBytes(100)}'), findsNothing);

      // New analysis (the server returns the group again, e.g. restored from Trash).
      startsAs = analysisStatusJson('done', result: analysisResult());
      await tester.tap(find.byTooltip('Analisar outra vez'));
      await tester.pumpAndSettle();
      await openTab(tester, 'Duplicados');
      expect(find.text('3 cópias de ${formatBytes(100)}'), findsOneWidget);
    });

    testWidgets('a pasta aberta volta à raiz', (tester) async {
      await pumpScreen(tester);
      await tester.tap(find.text('fotos'));
      await tester.pumpAndSettle();
      startsAs = analysisStatusJson('done', result: analysisResult());
      await tester.tap(find.byTooltip('Analisar outra vez'));
      await tester.pump();
      await tester.pump(_poll);
      await tester.pumpAndSettle();
      expect(find.text('O que ocupa mais em fotos'), findsNothing);
      expect(find.text('O que ocupa mais'), findsOneWidget);
    });
  });
}
