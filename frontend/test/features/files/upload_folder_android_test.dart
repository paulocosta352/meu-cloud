import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/platform/local_files.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/features/files/files_screen.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_browser_files.dart';
import '../../helpers/fake_folder_picker.dart';

/// "Upload folder" on Android: a FolderPicker (SAF) without BrowserFiles.
void main() {
  late FakeApiClient api;
  late FakeFolderPicker folders;

  setUp(() {
    api = FakeApiClient();
    folders = FakeFolderPicker();
    api.responder = (r) async {
      if (r.method == 'GET' && r.path == '/files') return {'entries': []};
      if (r.method == 'POST' && r.path == '/uploads') {
        return {'id': 'u1', 'offset': 0, 'chunkSize': 1 << 20};
      }
      if (r.method == 'PATCH') {
        return {'offset': r.query!['length'], 'done': true};
      }
      return {};
    };
  });

  Future<void> pump(WidgetTester tester, {Size? size}) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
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
          folderPicker: folders,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<Map<dynamic, dynamic>> uploadsCreated() => [
    for (final r in api.requests)
      if (r.method == 'POST' && r.path == '/uploads') r.data! as Map,
  ];

  testWidgets('ecrã largo: o botão "Enviar pasta" usa o seletor do sistema', (
    tester,
  ) async {
    await pump(tester);
    folders.next = FolderPick(
      files: [memFile('Fotos/a.jpg', 'aa')],
      folders: const ['Fotos'],
    );
    await tester.tap(find.byTooltip('Enviar pasta'));
    await tester.pumpAndSettle();
    expect(folders.calls, 1);
    expect(uploadsCreated(), [
      {'path': 'Fotos', 'name': 'a.jpg', 'size': 2},
    ]);
  });

  testWidgets('ecrã estreito: "Enviar pasta" aparece em "Mais opções"', (
    tester,
  ) async {
    await pump(tester, size: const Size(400, 800));
    expect(find.byTooltip('Enviar pasta'), findsNothing);
    folders.next = FolderPick(files: [memFile('P/a.txt', 'a')]);

    await tester.tap(find.byTooltip('Mais opções'));
    await tester.pumpAndSettle();
    expect(find.text('Enviar pasta'), findsOneWidget);
    await tester.tap(find.text('Enviar pasta'));
    await tester.pumpAndSettle();

    expect(folders.calls, 1);
    expect(uploadsCreated().single['path'], 'P');
  });

  testWidgets('cancelar o seletor do sistema não envia nada nem dá erro', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Enviar pasta'));
    await tester.pumpAndSettle();
    expect(folders.calls, 1);
    expect(uploadsCreated(), isEmpty);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('pasta escolhida sem nada dentro não envia nada', (tester) async {
    await pump(tester);
    folders.next = const FolderPick(files: [], folders: []);
    await tester.tap(find.byTooltip('Enviar pasta'));
    await tester.pumpAndSettle();
    expect(uploadsCreated(), isEmpty);
    expect(api.requests.where((r) => r.path == '/files/folders'), isEmpty);
  });

  testWidgets(
    'erro do lado nativo (PlatformException) aparece numa mensagem amigável',
    (tester) async {
      await pump(tester);
      folders.error = PlatformException(code: 'saf', message: 'sem permissão');
      await tester.tap(find.byTooltip('Enviar pasta'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Não foi possível ler a pasta: Algo correu mal. Tenta outra vez.',
        ),
        findsOneWidget,
      );
      expect(uploadsCreated(), isEmpty);
    },
  );

  testWidgets('erro nativo também aparece quando se usa o menu estreito', (
    tester,
  ) async {
    await pump(tester, size: const Size(400, 800));
    folders.error = PlatformException(code: 'saf', message: 'sem permissão');
    await tester.tap(find.byTooltip('Mais opções'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enviar pasta'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Não foi possível ler a pasta: Algo correu mal. Tenta outra vez.',
      ),
      findsOneWidget,
    );
  });
}
