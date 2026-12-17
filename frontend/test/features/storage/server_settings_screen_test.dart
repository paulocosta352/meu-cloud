import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/access/access_repository.dart';
import 'package:meu_cloud/features/access/access_screen.dart';
import 'package:meu_cloud/features/disks/disks_repository.dart';
import 'package:meu_cloud/features/disks/disks_screen.dart';
import 'package:meu_cloud/features/external/external_folders_screen.dart';
import 'package:meu_cloud/features/external/external_repository.dart';
import 'package:meu_cloud/features/gamedisk/gamedisk_repository.dart';
import 'package:meu_cloud/features/gamedisk/gamedisk_screen.dart';
import 'package:meu_cloud/features/health/health_repository.dart';
import 'package:meu_cloud/features/health/health_screen.dart';
import 'package:meu_cloud/features/network/network_repository.dart';
import 'package:meu_cloud/features/network/network_screen.dart';
import 'package:meu_cloud/features/server_backup/server_backup_repository.dart';
import 'package:meu_cloud/features/server_backup/server_backup_screen.dart';
import 'package:meu_cloud/features/storage/migration_screen.dart';
import 'package:meu_cloud/features/storage/server_settings_screen.dart';
import 'package:meu_cloud/features/storage/storage_repository.dart';

import '../../helpers/fake_api_client.dart';

void main() {
  late FakeApiClient api;

  setUp(() {
    api = FakeApiClient();
    // The opened screens fetch data from the server: here it's enough that they show the error.
    api.responder = (_) async => throw const ApiException(
      code: 'X',
      message: 'Sem dados',
      statusCode: 500,
    );
  });

  /// Screen with every repository; each parameter set to `false` leaves that one null.
  /// With [all] set to `false` only storage (required) is passed.
  Future<void> pumpScreen(
    WidgetTester tester, {
    bool all = true,
    bool disks = true,
    bool external = true,
    bool games = true,
    bool health = true,
    bool backup = true,
    bool access = true,
    bool network = true,
  }) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: ServerSettingsScreen(
          storage: StorageRepository(api),
          disks: all && disks ? DisksRepository(api) : null,
          external: all && external ? ExternalRepository(api) : null,
          games: all && games ? GameDiskRepository(api) : null,
          health: all && health ? HealthRepository(api) : null,
          serverBackup: all && backup ? ServerBackupRepository(api) : null,
          access: all && access ? AccessRepository(api) : null,
          network: all && network ? NetworkRepository(api) : null,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('conteúdo', () {
    testWidgets('mostra o título e as três secções', (tester) async {
      await pumpScreen(tester);
      expect(find.text('Definições do servidor'), findsOneWidget);
      expect(find.text('Armazenamento'), findsOneWidget);
      expect(find.text('Proteção dos ficheiros'), findsOneWidget);
      expect(find.text('Rede e acesso'), findsOneWidget);
    });

    testWidgets('com todos os repositórios mostra os oito atalhos e a ajuda', (
      tester,
    ) async {
      await pumpScreen(tester);
      expect(find.byType(ListTile), findsNWidgets(8));
      for (final title in [
        'Discos e redundância',
        'Mudar de disco',
        'Pastas dos discos',
        'Disco de jogos',
        'Saúde dos discos',
        'Backup para fora',
        'Acesso de fora de casa',
        'Rede',
      ]) {
        expect(find.text(title), findsOneWidget, reason: title);
      }
      expect(
        find.text(
          'Escolher os discos e juntá-los (um disco, espelho ou paridade)',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Cópia encriptada para a nuvem, outro disco ou SFTP'),
        findsOneWidget,
      );
      expect(
        find.text('Tráfego em tempo real e testes de velocidade'),
        findsOneWidget,
      );
    });

    testWidgets('só com o armazenamento fica apenas "Mudar de disco"', (
      tester,
    ) async {
      await pumpScreen(tester, all: false);
      expect(find.byType(ListTile), findsOneWidget);
      expect(find.text('Mudar de disco'), findsOneWidget);
      expect(find.text('Discos e redundância'), findsNothing);
      expect(find.text('Saúde dos discos'), findsNothing);
      expect(find.text('Rede'), findsNothing);
    });

    testWidgets('cada atalho só aparece se o seu repositório foi dado', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        disks: false,
        external: false,
        games: false,
        health: false,
        backup: false,
        access: false,
      );
      expect(find.byType(ListTile), findsNWidgets(2));
      expect(find.text('Mudar de disco'), findsOneWidget);
      expect(find.text('Rede'), findsOneWidget);
      expect(find.text('Discos e redundância'), findsNothing);
      expect(find.text('Pastas dos discos'), findsNothing);
      expect(find.text('Disco de jogos'), findsNothing);
      expect(find.text('Saúde dos discos'), findsNothing);
      expect(find.text('Backup para fora'), findsNothing);
      expect(find.text('Acesso de fora de casa'), findsNothing);
    });
  });

  group('navegação', () {
    /// Taps the shortcut, checks the screen opened and that back returns to the list.
    Future<void> tapAndExpect(
      WidgetTester tester, {
      required String title,
      required Type screen,
    }) async {
      await pumpScreen(tester);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(find.byType(screen), findsOneWidget);
      expect(find.byType(ServerSettingsScreen), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(screen), findsNothing);
      expect(find.byType(ServerSettingsScreen), findsOneWidget);
    }

    testWidgets('"Discos e redundância" abre o ecrã dos discos', (
      tester,
    ) async {
      await tapAndExpect(
        tester,
        title: 'Discos e redundância',
        screen: DisksScreen,
      );
    });

    testWidgets('"Mudar de disco" abre a migração', (tester) async {
      await tapAndExpect(
        tester,
        title: 'Mudar de disco',
        screen: MigrationScreen,
      );
    });

    testWidgets('"Pastas dos discos" abre as pastas externas', (tester) async {
      await tapAndExpect(
        tester,
        title: 'Pastas dos discos',
        screen: ExternalFoldersScreen,
      );
    });

    testWidgets('"Disco de jogos" abre o disco de jogos', (tester) async {
      await tapAndExpect(
        tester,
        title: 'Disco de jogos',
        screen: GameDiskScreen,
      );
    });

    testWidgets('"Saúde dos discos" abre a saúde', (tester) async {
      await tapAndExpect(
        tester,
        title: 'Saúde dos discos',
        screen: HealthScreen,
      );
    });

    testWidgets('"Backup para fora" abre o backup com a rota com nome', (
      tester,
    ) async {
      await pumpScreen(tester);
      await tester.tap(find.text('Backup para fora'));
      await tester.pumpAndSettle();
      expect(find.byType(ServerBackupScreen), findsOneWidget);
      final route = ModalRoute.of(
        tester.element(find.byType(ServerBackupScreen)),
      );
      expect(route!.settings.name, ServerBackupScreen.routeName);
    });

    testWidgets('"Acesso de fora de casa" abre o acesso', (tester) async {
      await tapAndExpect(
        tester,
        title: 'Acesso de fora de casa',
        screen: AccessScreen,
      );
    });

    testWidgets('"Rede" abre o ecrã da rede', (tester) async {
      await tapAndExpect(tester, title: 'Rede', screen: NetworkScreen);
    });
  });
}
