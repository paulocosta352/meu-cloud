import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/core/platform/local_files.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/features/files/files_screen.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_browser_files.dart';
import '../../helpers/fake_file_picker.dart';

/// Web: "Enviar pasta" e arrastar-e-largar (com um BrowserFiles falso).
void main() {
  late FakeApiClient api;
  late FakeBrowserFiles browser;
  late FakeFilePicker picker;
  final originalPicker = FilePickerPlatform.instance;

  setUp(() {
    api = FakeApiClient();
    browser = FakeBrowserFiles();
    picker = FakeFilePicker();
    FilePickerPlatform.instance = picker;
    api.responder = (r) async {
      if (r.method == 'GET' && r.path == '/files') {
        final path = r.query!['path'];
        return {
          'entries': [
            if (path == '')
              {
                'name': 'docs',
                'path': 'docs',
                'type': 'folder',
                'itemCount': 0,
                'modifiedAt': '2026-01-01T00:00:00Z',
              },
          ],
        };
      }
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
      return {};
    };
  });
  tearDown(() => FilePickerPlatform.instance = originalPicker);

  Future<void> pump(
    WidgetTester tester, {
    bool withBrowser = true,
    Size? size,
  }) async {
    if (size != null) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }
    await tester.pumpWidget(
      MaterialApp(
        home: FilesScreen(
          files: FilesRepository(api),
          user: const User(id: 1, username: 'paulo', role: 'user'),
          onLogout: () {},
          browserFiles: withBrowser ? browser : null,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<Map<dynamic, dynamic>> uploadsCreated() => [
    for (final r in api.requests)
      if (r.method == 'POST' && r.path == '/uploads') r.data! as Map,
  ];
  List<RecordedRequest> foldersCreated() => api.requests
      .where((r) => r.method == 'POST' && r.path == '/files/folders')
      .toList();
  int listings() =>
      api.requests.where((r) => r.method == 'GET' && r.path == '/files').length;

  testWidgets(
    'iOS (sem browser nem seletor de pastas): não há "Enviar pasta"',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await pump(tester, withBrowser: false);
      expect(find.byTooltip('Enviar pasta'), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets('Android: "Enviar pasta" usa o seletor de pastas do sistema', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await pump(tester, withBrowser: false);
    expect(find.byTooltip('Enviar pasta'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  group('Enviar pasta', () {
    testWidgets('envia cada ficheiro para a sua subpasta e cria as vazias', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.text('docs'));
      await tester.pumpAndSettle();
      final before = listings();
      browser.nextFolder = FolderPick(
        files: [
          memFile('Fotos/a.jpg', 'aa'),
          memFile('Fotos/2024/b.jpg', 'bbb'),
        ],
        folders: const ['Fotos', 'Fotos/2024', 'Fotos/vazia'],
      );

      await tester.tap(find.byTooltip('Enviar pasta'));
      await tester.pumpAndSettle();

      expect(browser.folderCalls, 1);
      expect(uploadsCreated(), [
        {'path': 'docs/Fotos', 'name': 'a.jpg', 'size': 2},
        {'path': 'docs/Fotos/2024', 'name': 'b.jpg', 'size': 3},
      ]);
      final folder = foldersCreated().single;
      expect(folder.query, {'space': 'personal'});
      expect(folder.data, {'path': 'docs/Fotos', 'name': 'vazia'});
      expect(
        find.text('2 ficheiro(s) enviado(s) · 1 pasta(s) vazia(s) criada(s)'),
        findsOneWidget,
      );
      expect(listings(), before + 1); // recarregou a lista
    });

    testWidgets('cancelar o seletor de pastas não envia nada', (tester) async {
      await pump(tester);
      await tester.tap(find.byTooltip('Enviar pasta'));
      await tester.pumpAndSettle();
      expect(browser.folderCalls, 1);
      expect(uploadsCreated(), isEmpty);
    });

    testWidgets('ecrã estreito: "Enviar pasta" está em "Mais opções"', (
      tester,
    ) async {
      await pump(tester, size: const Size(400, 800));
      expect(find.byTooltip('Enviar pasta'), findsNothing);
      browser.nextFolder = FolderPick(files: [memFile('P/a.txt', 'a')]);
      await tester.tap(find.byTooltip('Mais opções'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enviar pasta'));
      await tester.pumpAndSettle();
      expect(uploadsCreated().single['path'], 'P');
    });

    testWidgets(
      'um ficheiro com nome inválido não impede os outros; pasta já existente não é erro',
      (tester) async {
        await pump(tester);
        final normal = api.responder;
        api.responder = (r) async {
          if (r.method == 'POST' &&
              r.path == '/uploads' &&
              (r.data! as Map)['name'] == 'con.txt') {
            throw const ApiException(
              code: 'INVALID_NAME',
              message: 'Nome inválido',
              statusCode: 400,
            );
          }
          if (r.path == '/files/folders') {
            throw const ApiException(
              code: 'ALREADY_EXISTS',
              message: 'Já existe',
              statusCode: 409,
            );
          }
          return normal(r);
        };
        browser.nextFolder = FolderPick(
          files: [memFile('P/con.txt', 'x'), memFile('P/ok.txt', 'y')],
          folders: const ['P', 'P/existe'],
        );
        await tester.tap(find.byTooltip('Enviar pasta'));
        await tester.pumpAndSettle();
        expect(
          find.text(
            '1 ficheiro(s) enviado(s) · 1 com erro: "P/con.txt" (Nome inválido)',
          ),
          findsOneWidget,
        );
      },
    );
  });

  testWidgets('na web, "Enviar" usa o seletor do browser (não o file_picker)', (
    tester,
  ) async {
    await pump(tester);
    browser.nextFiles = FolderPick(files: [memFile('a.txt', 'abc')]);
    await tester.tap(find.text('Enviar'));
    await tester.pumpAndSettle();
    expect(browser.fileCalls, 1);
    expect(picker.calls, 0);
    expect(uploadsCreated(), [
      {'path': '', 'name': 'a.txt', 'size': 3},
    ]);
    expect(find.text('1 ficheiro(s) enviado(s)'), findsOneWidget);
  });

  group('arrastar e largar', () {
    testWidgets('arrastar por cima mostra o destino; ao sair desaparece', (
      tester,
    ) async {
      await pump(tester);
      browser.onDragOver!(true);
      await tester.pump();
      expect(find.text('Larga para enviar para "Pessoal"'), findsOneWidget);
      browser.onDragOver!(false);
      await tester.pump();
      expect(find.textContaining('Larga para enviar'), findsNothing);

      await tester.tap(find.text('docs'));
      await tester.pumpAndSettle();
      browser.onDragOver!(true);
      await tester.pump();
      expect(find.text('Larga para enviar para "docs"'), findsOneWidget);
    });

    testWidgets('no espaço partilhado, o destino é "Partilhado"', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.text('Partilhado'));
      await tester.pumpAndSettle();
      browser.onDragOver!(true);
      await tester.pump();
      expect(find.text('Larga para enviar para "Partilhado"'), findsOneWidget);
    });

    testWidgets('largar ficheiros envia-os para a pasta atual', (tester) async {
      await pump(tester);
      await tester.tap(find.text('docs'));
      await tester.pumpAndSettle();
      browser.onDrop!(
        Future.value(
          FolderPick(
            files: [memFile('x.txt', 'xy'), memFile('Album/y.jpg', 'y')],
            folders: const ['Album'],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(uploadsCreated(), [
        {'path': 'docs', 'name': 'x.txt', 'size': 2},
        {'path': 'docs/Album', 'name': 'y.jpg', 'size': 1},
      ]);
      expect(
        foldersCreated(),
        isEmpty,
      ); // "Album" tem ficheiros: o envio cria-a
      expect(find.text('2 ficheiro(s) enviado(s)'), findsOneWidget);
    });

    testWidgets('largar só uma pasta vazia cria-a', (tester) async {
      await pump(tester);
      browser.onDrop!(
        Future.value(const FolderPick(files: [], folders: ['Vazia'])),
      );
      await tester.pumpAndSettle();
      expect(foldersCreated().single.data, {'path': '', 'name': 'Vazia'});
      expect(find.text('1 pasta(s) vazia(s) criada(s)'), findsOneWidget);
    });

    testWidgets('com outro ecrã por cima, não mostra o aviso nem envia', (
      tester,
    ) async {
      await pump(tester);
      Navigator.of(tester.element(find.byType(FilesScreen))).push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Outro ecrã')),
        ),
      );
      await tester.pumpAndSettle();
      browser.onDragOver!(true);
      await tester.pump();
      expect(find.textContaining('Larga para enviar'), findsNothing);
      browser.onDrop!(Future.value(FolderPick(files: [memFile('a', 'a')])));
      await tester.pumpAndSettle();
      expect(uploadsCreated(), isEmpty);
    });

    testWidgets('erro ao ler o que foi largado aparece numa mensagem', (
      tester,
    ) async {
      await pump(tester);
      browser.onDrop!(Future.error(StateError('sem acesso')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Não foi possível ler o que foi largado'),
        findsOneWidget,
      );
    });

    testWidgets('largar durante um envio pede para esperar', (tester) async {
      await pump(tester);
      final patch = Completer<Map<String, dynamic>>();
      final normal = api.responder;
      api.responder = (r) async {
        if (r.method == 'PATCH') return patch.future;
        return normal(r);
      };
      browser.nextFolder = FolderPick(files: [memFile('P/a', 'a')]);
      await tester.tap(find.byTooltip('Enviar pasta'));
      await tester.pump();
      await tester.pump();

      browser.onDrop!(Future.value(FolderPick(files: [memFile('b', 'b')])));
      await tester.pump();
      await tester.pump();
      expect(
        find.text('Já há um envio a decorrer. Espera que termine.'),
        findsOneWidget,
      );

      patch.complete({'offset': 1, 'done': true});
      await tester.pumpAndSettle();
      expect(uploadsCreated().map((d) => d['name']), ['a']);
    });

    testWidgets('ao sair do ecrã deixa de ouvir', (tester) async {
      await pump(tester);
      expect(browser.stopped, isFalse);
      await tester.pumpWidget(const SizedBox());
      expect(browser.stopped, isTrue);
    });
  });
}
