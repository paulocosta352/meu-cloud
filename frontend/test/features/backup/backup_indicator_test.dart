import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/backup/backup_indicator.dart';
import 'package:meu_cloud/features/backup/backup_settings.dart';
import 'package:meu_cloud/features/backup/photo_backup.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_backup.dart';

void main() {
  late MemoryBackupStore store;
  late PhotoBackup backup;
  var opened = 0;

  setUp(() async {
    store = MemoryBackupStore();
    opened = 0;
    backup = PhotoBackup(
      api: FakeApiClient(),
      store: store,
      library: FakeMediaLibrary(),
      network: FakeNetwork(),
      scheduler: FakeScheduler(),
      runnerFactory: () => FakeRunner([], null),
    );
    await backup.start(const User(id: 1, username: 'paulo', role: 'user'));
  });

  Future<void> pumpIndicator(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            actions: [
              BackupIndicator(
                backup: backup,
                onOpen: () => opened++,
                refreshEvery: const Duration(seconds: 1),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('a enviar mostra o progresso e quantas faltam', (tester) async {
    store.status = const BackupStatus(
      phase: BackupPhase.running,
      total: 10,
      done: 4,
      remaining: 6,
    );
    await pumpIndicator(tester);
    expect(find.byType(IconButton), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('6'), findsOneWidget);
    expect(find.byTooltip('Backup de fotos: faltam 6'), findsOneWidget);
  });

  testWidgets('à espera de Wi-Fi com fotos por enviar mostra nuvem cortada', (
    tester,
  ) async {
    store.status = const BackupStatus(
      phase: BackupPhase.waitingWifi,
      remaining: 3,
    );
    await pumpIndicator(tester);
    expect(find.byIcon(Icons.cloud_off), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('à espera de rede com fotos por enviar também aparece', (
    tester,
  ) async {
    store.status = const BackupStatus(
      phase: BackupPhase.waitingNetwork,
      remaining: 1,
    );
    await pumpIndicator(tester);
    expect(find.byIcon(Icons.cloud_off), findsOneWidget);
  });

  testWidgets('à espera mas sem fotos por enviar fica escondido', (
    tester,
  ) async {
    store.status = const BackupStatus(phase: BackupPhase.waitingWifi);
    await pumpIndicator(tester);
    expect(find.byType(IconButton), findsNothing);
  });

  testWidgets('em repouso fica escondido mesmo com fotos em falta', (
    tester,
  ) async {
    store.status = const BackupStatus(remaining: 5);
    await pumpIndicator(tester);
    expect(find.byType(IconButton), findsNothing);
  });

  testWidgets('sem nada por fazer fica escondido', (tester) async {
    await pumpIndicator(tester);
    expect(find.byType(IconButton), findsNothing);
  });

  testWidgets('aparece quando o estado muda para a enviar', (tester) async {
    await pumpIndicator(tester);
    expect(find.byType(IconButton), findsNothing);

    store.status = const BackupStatus(
      phase: BackupPhase.running,
      total: 2,
      done: 0,
      remaining: 2,
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.byType(IconButton), findsOneWidget);

    store.status = const BackupStatus();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.byType(IconButton), findsNothing);
  });

  testWidgets('tocar chama onOpen', (tester) async {
    store.status = const BackupStatus(
      phase: BackupPhase.running,
      total: 2,
      remaining: 2,
    );
    await pumpIndicator(tester);
    await tester.tap(find.byType(IconButton));
    expect(opened, 1);
  });
}
