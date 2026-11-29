import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/features/disks/disks_repository.dart';
import 'package:meu_cloud/features/disks/disks_screen.dart';
import 'package:meu_cloud/features/storage/storage_repository.dart';
import 'package:meu_cloud/features/storage/storage_screen.dart';

import '../../helpers/disks_json.dart';
import '../../helpers/fake_api_client.dart';
import '../../helpers/storage_json.dart';

void main() {
  late FakeApiClient api;

  setUp(() {
    api = FakeApiClient();
    api.responder = (r) async {
      if (r.path == '/admin/disks') return overviewJson();
      if (r.path == '/admin/disks/job') return {'job': null};
      return storageJson(admin: true);
    };
  });

  Future<void> pumpWith(
    WidgetTester tester, {
    bool isAdmin = true,
    bool withDisks = true,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: StorageScreen(
          storage: StorageRepository(api),
          isAdmin: isAdmin,
          disks: withDisks ? DisksRepository(api) : null,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  const tooltip = 'Discos e redundância';

  testWidgets('admin com disks: mostra o botão dos discos', (tester) async {
    await pumpWith(tester);
    expect(find.byTooltip(tooltip), findsOneWidget);
  });

  testWidgets('utilizador normal não vê o botão nem faz pedidos de discos', (
    tester,
  ) async {
    api.responder = (_) async => storageJson();
    await pumpWith(tester, isAdmin: false);
    expect(find.byTooltip(tooltip), findsNothing);
    expect(api.requests.where((r) => r.path.contains('/admin/disks')), isEmpty);
  });

  testWidgets('admin sem disks não vê o botão', (tester) async {
    await pumpWith(tester, withDisks: false);
    expect(find.byTooltip(tooltip), findsNothing);
  });

  testWidgets('só abrir o ecrã de armazenamento não faz pedidos de discos', (
    tester,
  ) async {
    await pumpWith(tester);
    expect(api.requests.where((r) => r.path.contains('/admin/disks')), isEmpty);
  });

  testWidgets('tocar no botão abre o ecrã dos discos e pede a visão geral', (
    tester,
  ) async {
    await pumpWith(tester);
    await tester.tap(find.byTooltip(tooltip));
    await tester.pumpAndSettle();
    expect(find.byType(DisksScreen), findsOneWidget);
    expect(find.text('Disco B'), findsOneWidget);
    expect(
      api.requests.where((r) => r.method == 'GET' && r.path == '/admin/disks'),
      hasLength(1),
    );
  });
}
