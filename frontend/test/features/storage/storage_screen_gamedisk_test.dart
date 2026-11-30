import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/features/gamedisk/gamedisk_repository.dart';
import 'package:meu_cloud/features/gamedisk/gamedisk_screen.dart';
import 'package:meu_cloud/features/storage/storage_repository.dart';
import 'package:meu_cloud/features/storage/storage_screen.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/gamedisk_json.dart';
import '../../helpers/storage_json.dart';

void main() {
  late FakeApiClient api;

  setUp(() {
    api = FakeApiClient();
    api.responder = (r) async {
      if (r.path == '/admin/game-disks') return gameOverviewJson();
      return storageJson(admin: true);
    };
  });

  Future<void> pumpWith(
    WidgetTester tester, {
    bool isAdmin = true,
    bool withGames = true,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: StorageScreen(
          storage: StorageRepository(api),
          isAdmin: isAdmin,
          games: withGames ? GameDiskRepository(api) : null,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  const tooltip = 'Disco de jogos';
  bool askedGames() => api.requests.any((r) => r.path.contains('game-disks'));

  testWidgets('admin com games: mostra o botão do disco de jogos', (
    tester,
  ) async {
    await pumpWith(tester);
    expect(find.byTooltip(tooltip), findsOneWidget);
  });

  testWidgets('utilizador normal não vê o botão nem faz pedidos', (
    tester,
  ) async {
    api.responder = (_) async => storageJson();
    await pumpWith(tester, isAdmin: false);
    expect(find.byTooltip(tooltip), findsNothing);
    expect(askedGames(), isFalse);
  });

  testWidgets('admin sem games não vê o botão', (tester) async {
    await pumpWith(tester, withGames: false);
    expect(find.byTooltip(tooltip), findsNothing);
  });

  testWidgets('só abrir o ecrã de armazenamento não pede discos de jogos', (
    tester,
  ) async {
    await pumpWith(tester);
    expect(askedGames(), isFalse);
  });

  testWidgets('tocar no botão abre o ecrã e pede a visão geral', (
    tester,
  ) async {
    await pumpWith(tester);
    await tester.tap(find.byTooltip(tooltip));
    await tester.pumpAndSettle();
    expect(find.byType(GameDiskScreen), findsOneWidget);
    expect(find.text('jogos'), findsOneWidget);
    expect(
      api.requests.where(
        (r) => r.method == 'GET' && r.path == '/admin/game-disks',
      ),
      hasLength(1),
    );
  });
}
