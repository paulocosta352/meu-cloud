import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/backup/backup_screen.dart';
import 'package:meu_cloud/features/backup/backup_settings.dart';
import 'package:meu_cloud/features/backup/media_library.dart';
import 'package:meu_cloud/features/backup/photo_backup.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/features/files/files_screen.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_backup.dart';
import '../../helpers/home_navigation.dart';

void main() {
  late MemoryBackupStore store;
  late FakeMediaLibrary library;
  late FakeScheduler scheduler;
  late List<int> runs;
  late PhotoBackup backup;
  final now = DateTime(2026, 11, 25, 10);

  setUp(() async {
    store = MemoryBackupStore();
    library = FakeMediaLibrary();
    scheduler = FakeScheduler();
    runs = [];
    backup = PhotoBackup(
      api: FakeApiClient(),
      store: store,
      library: library,
      network: FakeNetwork(),
      scheduler: scheduler,
      runnerFactory: () => FakeRunner(runs, null),
    );
    await backup.start(const User(id: 1, username: 'paulo', role: 'user'));
  });

  void enabled([BackupStatus status = const BackupStatus()]) {
    store
      ..settings = const BackupSettings(
        enabled: true,
        albumIds: ['cam'],
        serverUrl: 'http://fake',
        owner: 'http://fake#1',
      )
      ..status = status;
  }

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: BackupScreen(
          backup: backup,
          now: () => now,
          refreshEvery: const Duration(seconds: 1),
        ),
      ),
    );
    await tester.pump();
  }

  // The screen re-reads the status on a timer: leave it at the end of each test.
  Future<void> close(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox());

  testWidgets('desligado: só o interruptor e a explicação', (tester) async {
    await pump(tester);
    expect(find.text('Backup automático'), findsOneWidget);
    expect(find.text('Fazer backup agora'), findsNothing);
    expect(find.textContaining('Fotos do telemóvel'), findsOneWidget);
    await close(tester);
  });

  testWidgets('ligar: escolhe a Câmara e mostra estado, opções e álbuns', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();

    expect(store.settings.enabled, isTrue);
    expect(scheduler.scheduled, [false]);
    expect(find.text('Fazer backup agora'), findsOneWidget);
    expect(find.text('Incluir vídeos'), findsOneWidget);
    expect(find.text('Usar dados móveis'), findsOneWidget);
    final camera = tester.widget<CheckboxListTile>(
      find.widgetWithText(CheckboxListTile, 'Camera'),
    );
    expect(camera.value, isTrue);
    final wa = tester.widget<CheckboxListTile>(
      find.widgetWithText(CheckboxListTile, 'WhatsApp Images'),
    );
    expect(wa.value, isFalse);
    await close(tester);
  });

  testWidgets('acesso recusado ao ligar: explica e oferece as definições', (
    tester,
  ) async {
    library
      ..answer = MediaAccess.denied
      ..currentAccess = MediaAccess.denied;
    await pump(tester);
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(
      find.text('Sem acesso às fotos, o backup não pode ser ligado.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Definições'));
    expect(library.settingsOpened, 1);
    await close(tester);
  });

  testWidgets('escolher álbuns, vídeos e dados móveis fica guardado', (
    tester,
  ) async {
    enabled();
    await pump(tester);
    await tester.tap(find.text('WhatsApp Images'));
    await tester.pump();
    expect(store.settings.albumIds, ['cam', 'wa']);
    await tester.tap(find.text('Camera'));
    await tester.pump();
    expect(store.settings.albumIds, ['wa']);

    await tester.tap(find.text('Incluir vídeos'));
    await tester.pump();
    expect(store.settings.includeVideos, isFalse);

    await tester.tap(find.text('Usar dados móveis'));
    await tester.pump();
    expect(store.settings.allowMobileData, isTrue);
    expect(scheduler.scheduled, [true]); // rescheduled without requiring Wi-Fi
    await close(tester);
  });

  group('estado', () {
    testWidgets('a copiar: quantas, qual e quanto dela', (tester) async {
      enabled(
        BackupStatus(
          phase: BackupPhase.running,
          total: 10,
          done: 2,
          currentName: 'IMG_1.jpg',
          currentSent: 1024,
          currentSize: 2048,
          lastRunAt: now,
        ),
      );
      await pump(tester);
      expect(find.text('A copiar 3 de 10'), findsOneWidget);
      expect(find.text('IMG_1.jpg · 1,0 KB de 2,0 KB'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      // While a run is in progress, the button is disabled.
      final button = tester.widget<ButtonStyleButton>(
        find.ancestor(
          of: find.text('Fazer backup agora'),
          matching: find.bySubtype<ButtonStyleButton>(),
        ),
      );
      expect(button.onPressed, isNull);
      await close(tester);
    });

    testWidgets('tudo copiado, com a hora da última verificação', (
      tester,
    ) async {
      enabled(
        BackupStatus(
          lastRunAt: now.subtract(const Duration(minutes: 5)),
          lastCompleteAt: now,
        ),
      );
      await pump(tester);
      expect(find.text('Tudo copiado'), findsOneWidget);
      expect(find.text('Última verificação: há 5 min'), findsOneWidget);
      await close(tester);
    });

    testWidgets('à espera de Wi-Fi, com o que falta', (tester) async {
      enabled(
        BackupStatus(
          phase: BackupPhase.waitingWifi,
          remaining: 4,
          lastRunAt: now,
        ),
      );
      await pump(tester);
      expect(find.text('À espera de Wi-Fi (4 por copiar)'), findsOneWidget);
      await close(tester);
    });

    testWidgets('erro e ficheiros não copiados', (tester) async {
      enabled(
        BackupStatus(
          phase: BackupPhase.error,
          message: 'Sem espaço',
          failures: const ['con.jpg (Nome inválido)'],
          lastRunAt: now,
        ),
      );
      await pump(tester);
      expect(find.text('O backup parou com um erro'), findsOneWidget);
      expect(find.text('Sem espaço'), findsOneWidget);
      expect(find.text('• con.jpg (Nome inválido)'), findsOneWidget);
      await close(tester);
    });

    testWidgets('o estado é relido sozinho (o backup pode correr noutro '
        'processo)', (tester) async {
      enabled();
      await pump(tester);
      expect(find.text('Ainda não correu'), findsOneWidget);
      store.status = BackupStatus(
        phase: BackupPhase.idle,
        remaining: 7,
        lastRunAt: now,
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(
        find.text('Faltam 7 — continua na próxima passagem'),
        findsOneWidget,
      );
      await close(tester);
    });

    testWidgets('sem acesso às fotos: botão para o dar', (tester) async {
      enabled();
      library.currentAccess = MediaAccess.denied;
      await pump(tester);
      expect(find.text('A app não tem acesso às fotos'), findsOneWidget);
      await tester.tap(find.text('Dar acesso'));
      await tester.pumpAndSettle();
      expect(library.requests, 1);
      expect(find.text('A app não tem acesso às fotos'), findsNothing);
      await close(tester);
    });
  });

  testWidgets('"Fazer backup agora" faz uma passagem', (tester) async {
    enabled();
    await pump(tester);
    await tester.tap(find.text('Fazer backup agora'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(runs, hasLength(1));
    await close(tester);
  });

  group('no ecrã dos ficheiros', () {
    Future<void> pumpFiles(WidgetTester tester, {PhotoBackup? with_}) async {
      final api = FakeApiClient()
        ..responder = (r) async => {'entries': <Object>[]};
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: FilesScreen(
            files: FilesRepository(api),
            user: const User(id: 1, username: 'paulo', role: 'user'),
            onLogout: () {},
            backup: with_,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tapHomeTab(tester, 'Mais');
      await tester.pumpAndSettle();
    }

    testWidgets('"Backup de fotos" em "Mais opções" abre o ecrã', (
      tester,
    ) async {
      await pumpFiles(tester, with_: backup);
      await tester.tap(find.text('Backup de fotos'));
      await tester.pumpAndSettle();
      expect(find.byType(BackupScreen), findsOneWidget);
      await close(tester);
    });

    testWidgets('na web (sem backup) não aparece', (tester) async {
      await pumpFiles(tester);
      expect(find.text('Backup de fotos'), findsNothing);
    });
  });
}
