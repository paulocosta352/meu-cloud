import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/features/files/files_screen.dart';
import 'package:meu_cloud/features/shares/shares_repository.dart';
import 'package:meu_cloud/features/trash/trash_repository.dart';
import 'package:meu_cloud/features/updates/update_indicator.dart';
import 'package:meu_cloud/features/updates/updates_repository.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/updates_json.dart';

void main() {
  late FakeApiClient api;
  var opened = 0;

  setUp(() {
    api = FakeApiClient();
    opened = 0;
    api.responder = (_) async => updatesJson(latest: '0.3.0');
  });

  Future<void> pumpIndicator(
    WidgetTester tester, {
    Duration every = const Duration(hours: 1),
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            actions: [
              UpdateIndicator(
                updates: UpdatesRepository(api),
                onOpen: () => opened++,
                refreshEvery: every,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('com versão nova mostra o aviso com a versão', (tester) async {
    await pumpIndicator(tester);
    expect(find.byType(IconButton), findsOneWidget);
    expect(find.byTooltip('Há uma versão nova: 0.3.0'), findsOneWidget);
    expect(find.byIcon(Icons.system_update_alt), findsOneWidget);
  });

  testWidgets('sem versão nova não mostra nada', (tester) async {
    api.responder = (_) async => updatesJson();
    await pumpIndicator(tester);
    expect(find.byType(IconButton), findsNothing);
  });

  testWidgets('a instalar mostra o ícone de transferência', (tester) async {
    api.responder = (_) async =>
        updatesJson(latest: '0.3.0', state: 'installing');
    await pumpIndicator(tester);
    expect(find.byIcon(Icons.downloading), findsOneWidget);
  });

  testWidgets('se o pedido falha, o aviso não aparece nem rebenta', (
    tester,
  ) async {
    api.responder = (_) async => throw const ApiException(
      code: 'NOT_FOUND',
      message: 'x',
      statusCode: 404,
    );
    await pumpIndicator(tester);
    expect(find.byType(IconButton), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tocar chama onOpen', (tester) async {
    await pumpIndicator(tester);
    await tester.tap(find.byType(IconButton));
    expect(opened, 1);
  });

  testWidgets('só lê o estado: nunca faz POST', (tester) async {
    await pumpIndicator(tester);
    expect(api.requests.map((r) => r.method).toSet(), {'GET'});
  });

  testWidgets('relê o estado periodicamente e o aviso some', (tester) async {
    await pumpIndicator(tester, every: const Duration(minutes: 5));
    expect(find.byType(IconButton), findsOneWidget);
    api.responder = (_) async => updatesJson();
    await tester.pump(const Duration(minutes: 5));
    await tester.pumpAndSettle();
    expect(api.requests, hasLength(2));
    expect(find.byType(IconButton), findsNothing);
  });

  group('na lista de ficheiros', () {
    Future<void> pumpFiles(WidgetTester tester, String role) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      api.responder = (r) async {
        if (r.path == '/admin/updates') return updatesJson(latest: '0.3.0');
        if (r.path == '/files') return {'entries': <dynamic>[]};
        return {};
      };
      await tester.pumpWidget(
        MaterialApp(
          home: FilesScreen(
            files: FilesRepository(api),
            user: User(id: 1, username: 'u', role: role),
            onLogout: () {},
            shares: SharesRepository(api),
            trash: TrashRepository(api),
            updates: UpdatesRepository(api),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('admin vê o aviso e tocar abre o ecrã Atualizações', (
      tester,
    ) async {
      await pumpFiles(tester, 'admin');
      final icon = find.byIcon(Icons.system_update_alt);
      expect(icon, findsOneWidget);
      await tester.tap(icon);
      await tester.pumpAndSettle();
      expect(find.text('Atualizações'), findsOneWidget);
      expect(find.text('Há uma versão nova: 0.3.0'), findsOneWidget);
    });

    testWidgets('utilizador normal não vê o aviso nem pede o estado', (
      tester,
    ) async {
      await pumpFiles(tester, 'user');
      expect(find.byIcon(Icons.system_update_alt), findsNothing);
      expect(api.requests.where((r) => r.path == '/admin/updates'), isEmpty);
    });
  });
}
