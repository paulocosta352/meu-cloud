import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/features/access/access_repository.dart';
import 'package:meu_cloud/features/access/access_screen.dart';
import 'package:meu_cloud/features/storage/storage_repository.dart';
import 'package:meu_cloud/features/storage/storage_screen.dart';

import '../../helpers/access_json.dart';
import '../../helpers/fake_api_client.dart';
import '../../helpers/storage_json.dart';

void main() {
  late FakeApiClient api;

  setUp(() {
    api = FakeApiClient();
    api.responder = (r) async {
      if (r.path == '/admin/access') return accessJson();
      return storageJson(admin: true);
    };
  });

  Future<void> pumpWith(
    WidgetTester tester, {
    bool isAdmin = true,
    bool withAccess = true,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: StorageScreen(
          storage: StorageRepository(api),
          isAdmin: isAdmin,
          access: withAccess ? AccessRepository(api) : null,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('admin com access: mostra o botão do acesso de fora de casa', (
    tester,
  ) async {
    await pumpWith(tester);
    expect(find.byTooltip('Acesso de fora de casa'), findsOneWidget);
  });

  testWidgets('utilizador normal não vê o botão nem faz pedidos de acesso', (
    tester,
  ) async {
    api.responder = (_) async => storageJson();
    await pumpWith(tester, isAdmin: false);
    expect(find.byTooltip('Acesso de fora de casa'), findsNothing);
    expect(api.requests.where((r) => r.path.contains('access')), isEmpty);
  });

  testWidgets('admin sem access não vê o botão', (tester) async {
    await pumpWith(tester, withAccess: false);
    expect(find.byTooltip('Acesso de fora de casa'), findsNothing);
  });

  testWidgets('só abrir o ecrã de armazenamento não faz pedidos de acesso', (
    tester,
  ) async {
    await pumpWith(tester);
    expect(api.requests.where((r) => r.path.contains('access')), isEmpty);
  });

  testWidgets('tocar no botão abre o ecrã do acesso e pede o estado', (
    tester,
  ) async {
    await pumpWith(tester);
    await tester.tap(find.byTooltip('Acesso de fora de casa'));
    await tester.pumpAndSettle();
    expect(find.byType(AccessScreen), findsOneWidget);
    expect(find.text('Tailscale'), findsOneWidget);
    expect(api.requests.where((r) => r.path == '/admin/access'), hasLength(1));
  });
}
