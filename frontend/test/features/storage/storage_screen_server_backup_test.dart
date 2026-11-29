import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/features/server_backup/server_backup_repository.dart';
import 'package:meu_cloud/features/server_backup/server_backup_screen.dart';
import 'package:meu_cloud/features/storage/storage_repository.dart';
import 'package:meu_cloud/features/storage/storage_screen.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/server_backup_json.dart';
import '../../helpers/storage_json.dart';

void main() {
  late FakeApiClient api;

  setUp(() {
    api = FakeApiClient();
    api.responder = (r) async {
      if (r.path == '/admin/backup/targets') {
        return {
          'targets': [backupTargetJson()],
        };
      }
      if (r.path == '/admin/backup/status') return {'job': null, 'last': null};
      return storageJson(admin: true);
    };
  });

  Future<void> pumpWith(
    WidgetTester tester, {
    bool isAdmin = true,
    bool withBackup = true,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: StorageScreen(
          storage: StorageRepository(api),
          isAdmin: isAdmin,
          serverBackup: withBackup ? ServerBackupRepository(api) : null,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('admin com serverBackup: mostra o botão do backup para fora', (
    tester,
  ) async {
    await pumpWith(tester);
    expect(find.byTooltip('Backup para fora'), findsOneWidget);
  });

  testWidgets('utilizador normal não vê o botão', (tester) async {
    api.responder = (_) async => storageJson();
    await pumpWith(tester, isAdmin: false);
    expect(find.byTooltip('Backup para fora'), findsNothing);
    expect(api.requests.where((r) => r.path.contains('backup')), isEmpty);
  });

  testWidgets('admin sem serverBackup não vê o botão', (tester) async {
    await pumpWith(tester, withBackup: false);
    expect(find.byTooltip('Backup para fora'), findsNothing);
  });

  testWidgets('só abrir o ecrã de armazenamento não faz pedidos de backup', (
    tester,
  ) async {
    await pumpWith(tester);
    expect(
      api.requests.where((r) => r.path.contains('/admin/backup')),
      isEmpty,
    );
  });

  testWidgets('tocar no botão abre o ecrã do backup (com o nome da rota)', (
    tester,
  ) async {
    await pumpWith(tester);
    await tester.tap(find.byTooltip('Backup para fora'));
    await tester.pumpAndSettle();
    expect(find.byType(ServerBackupScreen), findsOneWidget);
    expect(find.text('Disco USB'), findsOneWidget);
    final route = ModalRoute.of(
      tester.element(find.byType(ServerBackupScreen)),
    );
    expect(route?.settings.name, ServerBackupScreen.routeName);
  });
}
