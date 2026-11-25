import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/features/files/files_screen.dart';
import 'package:meu_cloud/features/storage/storage_repository.dart';
import 'package:meu_cloud/features/storage/storage_screen.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/storage_json.dart';

void main() {
  late FakeApiClient api;

  setUp(() => api = FakeApiClient());

  Future<void> pumpScreen(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(home: StorageScreen(storage: StorageRepository(api))),
  );

  testWidgets('mostra um indicador enquanto carrega', (tester) async {
    final completer = Completer<Map<String, dynamic>>();
    api.responder = (_) => completer.future;
    await pumpScreen(tester);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    completer.complete(storageJson());
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('utilizador normal: disco, cloud e o seu espaço', (tester) async {
    api.responder = (_) async => storageJson();
    await pumpScreen(tester);
    await tester.pumpAndSettle();

    expect(find.text('Disponível'), findsOneWidget);
    expect(find.text('Pasta no servidor'), findsNothing);
    expect(find.text('1000 MB'), findsOneWidget); // total do disco
    expect(find.text('600 MB'), findsOneWidget); // livre
    expect(find.text('250 MB'), findsOneWidget); // outros
    expect(find.text('42'), findsOneWidget); // ficheiros na cloud
    await tester.scrollUntilVisible(find.text('O meu espaço'), 100);
    expect(find.text('50,0 MB · 10 ficheiro(s)'), findsOneWidget);
    expect(find.text('Por utilizador'), findsNothing);
  });

  testWidgets('admin: vê a pasta e o uso por utilizador', (tester) async {
    api.responder = (_) async => storageJson(admin: true);
    await pumpScreen(tester);
    await tester.pumpAndSettle();

    expect(find.text('/mnt/cloud'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('ana'), 100);
    expect(find.text('Por utilizador'), findsOneWidget);
    expect(find.text('20,0 MB · 2 ficheiro(s)'), findsOneWidget);
  });

  testWidgets('erro da API aparece no ecrã', (tester) async {
    api.responder = (_) async => throw const ApiException(
      code: 'STORAGE_UNAVAILABLE',
      message: 'Armazenamento indisponível',
      statusCode: 503,
    );
    await pumpScreen(tester);
    await tester.pumpAndSettle();
    expect(find.text('Armazenamento indisponível'), findsOneWidget);
  });

  testWidgets('Atualizar volta a pedir o estado', (tester) async {
    api.responder = (_) async => storageJson();
    await pumpScreen(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Atualizar'));
    await tester.pumpAndSettle();
    expect(api.requests.where((r) => r.path == '/storage'), hasLength(2));
  });

  group('botão no ecrã de ficheiros', () {
    const user = User(id: 1, username: 'paulo', role: 'user');

    Widget files({StorageRepository? storage}) => MaterialApp(
      home: FilesScreen(
        files: FilesRepository(api),
        user: user,
        onLogout: () {},
        storage: storage,
      ),
    );

    testWidgets('sem StorageRepository não aparece', (tester) async {
      api.responder = (_) async => {'entries': <dynamic>[]};
      await tester.pumpWidget(files());
      await tester.pumpAndSettle();
      expect(find.byTooltip('Armazenamento'), findsNothing);
    });

    testWidgets('abre o ecrã de armazenamento', (tester) async {
      api.responder = (r) async =>
          r.path == '/storage' ? storageJson() : {'entries': <dynamic>[]};
      await tester.pumpWidget(files(storage: StorageRepository(api)));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Armazenamento'));
      await tester.pumpAndSettle();
      expect(find.text('Disco do servidor'), findsOneWidget);
    });
  });
}
