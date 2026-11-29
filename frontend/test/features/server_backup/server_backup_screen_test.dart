import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/server_backup/add_server_backup_screen.dart';
import 'package:meu_cloud/features/server_backup/server_backup_repository.dart';
import 'package:meu_cloud/features/server_backup/server_backup_screen.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/server_backup_json.dart';

const _busy = ApiException(
  code: 'BACKUP_BUSY',
  message: 'Já está um backup a decorrer',
  statusCode: 409,
);

void main() {
  late FakeApiClient api;
  List<Map<String, dynamic>> targets = [];
  Map<String, dynamic>? job;
  Map<String, dynamic>? last;
  Map<String, dynamic>? verifyResult;

  setUp(() {
    api = FakeApiClient();
    targets = [backupTargetJson()];
    job = null;
    last = null;
    verifyResult = {
      'snapshot': 's',
      'chunks': 10,
      'missing': 0,
      'checked': 8,
      'damaged': 0,
    };
    api.responder = (r) async {
      switch (r.path) {
        case '/admin/backup/targets':
          return {'targets': targets};
        case '/admin/backup/status':
          return {'job': job, 'last': last};
        case '/admin/backup/targets/1/verify':
          return verifyResult!;
        default:
          return targets.isEmpty ? {} : targets.first;
      }
    };
  });

  Future<void> pumpScreen(WidgetTester tester, {bool settle = true}) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: ServerBackupScreen(
          backup: ServerBackupRepository(api),
          pollEvery: const Duration(milliseconds: 50),
        ),
      ),
    );
    // Com a barra indeterminada há uma animação infinita: não dá para esperar que assente.
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump();
    }
  }

  /// Fecha o ecrã para o temporizador de polling não ficar pendente.
  Future<void> closeScreen(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 200));
  }

  int count(String method, String path) =>
      api.requests.where((r) => r.method == method && r.path == path).length;

  Future<void> openMenu(WidgetTester tester, String item) async {
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(item));
    await tester.pumpAndSettle();
  }

  group('carregar', () {
    testWidgets('mostra um indicador enquanto carrega', (tester) async {
      final completer = Completer<Map<String, dynamic>>();
      api.responder = (_) => completer.future;
      await tester.pumpWidget(
        MaterialApp(
          home: ServerBackupScreen(backup: ServerBackupRepository(api)),
        ),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      completer.complete({'targets': <Object>[], 'job': null, 'last': null});
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('um erro ao carregar mostra a mensagem', (tester) async {
      api.responder = (_) async => throw _busy;
      await pumpScreen(tester);
      expect(find.text('Já está um backup a decorrer'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('sem destinos mostra o texto de vazio e o botão de adicionar', (
      tester,
    ) async {
      targets = [];
      await pumpScreen(tester);
      expect(find.textContaining('Ainda não há destinos'), findsOneWidget);
      expect(find.text('Adicionar destino'), findsOneWidget);
      expect(find.text('Fazer backup agora'), findsNothing);
    });

    testWidgets('pede os destinos e o estado', (tester) async {
      await pumpScreen(tester);
      expect(count('GET', '/admin/backup/targets'), 1);
      expect(count('GET', '/admin/backup/status'), 1);
    });
  });

  group('cartão do destino', () {
    testWidgets('mostra nome, onde fica, horário, último backup e quantidade', (
      tester,
    ) async {
      await pumpScreen(tester);
      expect(find.text('Disco USB'), findsOneWidget);
      expect(find.text('/mnt/usb/backup'), findsOneWidget);
      expect(find.text('Todos os dias às 03:00'), findsOneWidget);
      expect(find.textContaining('Último: '), findsOneWidget);
      expect(find.textContaining('120 ficheiros · 5,0 MB'), findsOneWidget);
      expect(find.text('2 backups guardados (máx. 30)'), findsOneWidget);
      expect(find.textContaining('Último erro'), findsNothing);
    });

    testWidgets('sem horário diz "Só à mão"', (tester) async {
      targets = [backupTargetJson(scheduleHour: null)];
      await pumpScreen(tester);
      expect(find.text('Só à mão'), findsOneWidget);
    });

    testWidgets(
      'sem backups diz que ainda não há e desativa "Ver e restaurar"',
      (tester) async {
        targets = [backupTargetJson(snapshots: 0)];
        await pumpScreen(tester);
        expect(find.text('Ainda não há nenhum backup'), findsOneWidget);
        final button = tester.widget<OutlinedButton>(
          find.ancestor(
            of: find.text('Ver e restaurar'),
            matching: find.byWidgetPredicate((w) => w is OutlinedButton),
          ),
        );
        expect(button.onPressed, isNull);
      },
    );

    testWidgets('mostra o último erro do destino', (tester) async {
      targets = [backupTargetJson(lastError: 'sem espaço')];
      await pumpScreen(tester);
      expect(find.text('Último erro: sem espaço'), findsOneWidget);
    });

    testWidgets('mostra um cartão por destino', (tester) async {
      targets = [
        backupTargetJson(),
        backupTargetJson(
          id: 2,
          name: 'Nuvem',
          kind: 's3',
          settings: {'bucket': 'cofre', 'prefix': 'meu-cloud'},
        ),
      ];
      await pumpScreen(tester);
      expect(find.text('Disco USB'), findsOneWidget);
      expect(find.text('Nuvem'), findsOneWidget);
      expect(find.text('cofre/meu-cloud'), findsOneWidget);
      expect(find.text('Fazer backup agora'), findsNWidgets(2));
    });

    testWidgets('o botão Adicionar abre o ecrã de juntar destino', (
      tester,
    ) async {
      await pumpScreen(tester);
      await tester.tap(find.text('Adicionar destino'));
      await tester.pumpAndSettle();
      expect(find.byType(AddServerBackupScreen), findsOneWidget);
    });
  });

  group('fazer backup agora', () {
    testWidgets('faz POST /run e mostra o progresso', (tester) async {
      await pumpScreen(tester);
      job = backupJobJson();
      await tester.tap(find.text('Fazer backup agora'));
      await tester.pump();
      await tester.pump();
      expect(count('POST', '/admin/backup/targets/1/run'), 1);
      expect(find.text('Backup para Disco USB'), findsOneWidget);
      expect(find.text('A enviar os ficheiros…'), findsOneWidget);
      expect(find.textContaining('4 de 10 ficheiros'), findsOneWidget);
      expect(
        find.text('512 B enviados (o resto já lá estava)'),
        findsOneWidget,
      );
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, 0.5);
      await closeScreen(tester);
    });

    testWidgets('durante o trabalho os botões ficam desativados', (
      tester,
    ) async {
      job = backupJobJson();
      await pumpScreen(tester);
      final run = tester.widget<ButtonStyleButton>(
        find.ancestor(
          of: find.text('Fazer backup agora'),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
        ),
      );
      expect(run.onPressed, isNull);
      await closeScreen(tester);
    });

    testWidgets('com polling: quando acaba mostra "Backup terminado"', (
      tester,
    ) async {
      job = backupJobJson();
      await pumpScreen(tester);
      expect(find.text('Backup para Disco USB'), findsOneWidget);

      job = null;
      last = backupResultJson();
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pumpAndSettle();

      expect(find.text('Backup para Disco USB'), findsNothing);
      expect(find.text('Backup terminado'), findsOneWidget);
      // Depois de acabar recarrega os destinos e deixa de perguntar o estado.
      expect(count('GET', '/admin/backup/targets'), 2);
      final statusCalls = count('GET', '/admin/backup/status');
      await tester.pump(const Duration(milliseconds: 300));
      expect(count('GET', '/admin/backup/status'), statusCalls);
    });

    testWidgets('com polling o progresso vai avançando', (tester) async {
      job = backupJobJson(bytesDone: 512);
      await pumpScreen(tester);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        0.25,
      );
      job = backupJobJson(bytesDone: 1536);
      await tester.pump(const Duration(milliseconds: 60));
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        0.75,
      );
      await closeScreen(tester);
    });

    testWidgets('um erro durante o polling é ignorado e tenta outra vez', (
      tester,
    ) async {
      job = backupJobJson();
      await pumpScreen(tester);
      api.responder = (r) async {
        if (r.path == '/admin/backup/status') throw _busy;
        return {'targets': targets};
      };
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('Backup para Disco USB'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await closeScreen(tester);
    });

    testWidgets('um restauro mostra "A restaurar de" sem a linha de enviados', (
      tester,
    ) async {
      job = backupJobJson(kind: 'restore', phase: 'restoring');
      await pumpScreen(tester);
      expect(find.text('A restaurar de Disco USB'), findsOneWidget);
      expect(find.text('A restaurar…'), findsOneWidget);
      expect(find.textContaining('enviados'), findsNothing);
      await closeScreen(tester);
    });

    for (final (phase, text) in [
      ('connecting', 'A ligar ao destino…'),
      ('scanning', 'A ver o que mudou…'),
      ('database', 'A copiar a base de dados…'),
      ('finishing', 'A terminar…'),
    ]) {
      testWidgets('fase $phase mostra "$text"', (tester) async {
        job = backupJobJson(phase: phase);
        await pumpScreen(tester);
        expect(find.text(text), findsOneWidget);
        await closeScreen(tester);
      });
    }

    testWidgets('ainda sem total conhecido a barra fica indeterminada', (
      tester,
    ) async {
      job = backupJobJson(
        phase: 'connecting',
        filesTotal: 0,
        bytesTotal: 0,
        bytesDone: 0,
        bytesUploaded: 0,
      );
      await pumpScreen(tester, settle: false);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        isNull,
      );
      expect(find.textContaining('0 de 0 ficheiros'), findsNothing);
      await closeScreen(tester);
    });

    testWidgets('um erro ao começar (BACKUP_BUSY) aparece numa mensagem', (
      tester,
    ) async {
      await pumpScreen(tester);
      final before = api.responder;
      api.responder = (r) async {
        if (r.method == 'POST') throw _busy;
        return before(r);
      };
      await tester.tap(find.text('Fazer backup agora'));
      await tester.pumpAndSettle();
      expect(find.text('Já está um backup a decorrer'), findsOneWidget);
      expect(find.text('Backup para Disco USB'), findsNothing);
    });

    testWidgets(
      'sair do ecrã cancela o polling (sem temporizadores pendentes)',
      (tester) async {
        job = backupJobJson();
        await pumpScreen(tester);
        await tester.pumpWidget(const SizedBox());
        final calls = count('GET', '/admin/backup/status');
        await tester.pump(const Duration(milliseconds: 300));
        expect(count('GET', '/admin/backup/status'), calls);
      },
    );
  });

  group('último resultado', () {
    testWidgets('sucesso mostra "Backup terminado" e a data', (tester) async {
      last = backupResultJson();
      await pumpScreen(tester);
      expect(find.text('Backup terminado'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(
        find.textContaining(RegExp(r'^\d{2}/\d{2}/2025 \d{2}:\d{2}$')),
        findsOneWidget,
      );
    });

    testWidgets('erro mostra "O backup falhou" com a mensagem', (tester) async {
      last = backupResultJson(ok: false, error: 'disco cheio');
      await pumpScreen(tester);
      expect(find.text('O backup falhou: disco cheio'), findsOneWidget);
      expect(find.byIcon(Icons.error), findsOneWidget);
    });

    testWidgets('restauro falhado mostra "O restauro falhou"', (tester) async {
      last = backupResultJson(kind: 'restore', ok: false, error: 'sem bloco');
      await pumpScreen(tester);
      expect(find.text('O restauro falhou: sem bloco'), findsOneWidget);
    });

    testWidgets('restauro com sucesso mostra os contadores', (tester) async {
      last = backupResultJson(
        kind: 'restore',
        restore: {'restored': 3, 'unchanged': 2, 'renamed': 1, 'skipped': 0},
      );
      await pumpScreen(tester);
      expect(
        find.textContaining(
          '3 ficheiros repostos, 2 já estavam iguais, 1 guardados',
        ),
        findsOneWidget,
      );
    });

    testWidgets('não mostra o resultado enquanto há um trabalho a decorrer', (
      tester,
    ) async {
      job = backupJobJson();
      last = backupResultJson();
      await pumpScreen(tester);
      expect(find.text('Backup terminado'), findsNothing);
      await closeScreen(tester);
    });
  });

  group('verificar', () {
    testWidgets('backup bom: mostra o diálogo com os detalhes', (tester) async {
      await pumpScreen(tester);
      await openMenu(tester, 'Verificar');
      expect(count('POST', '/admin/backup/targets/1/verify'), 1);
      expect(find.text('O backup está bom'), findsOneWidget);
      expect(
        find.textContaining('10 blocos no último backup, 0 em falta'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.verified), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('O backup está bom'), findsNothing);
    });

    testWidgets('blocos em falta ou estragados: "O backup tem problemas"', (
      tester,
    ) async {
      verifyResult = {
        'snapshot': 's',
        'chunks': 10,
        'missing': 2,
        'checked': 8,
        'damaged': 1,
      };
      await pumpScreen(tester);
      await openMenu(tester, 'Verificar');
      expect(find.text('O backup tem problemas'), findsOneWidget);
      expect(find.textContaining('2 em falta'), findsOneWidget);
      expect(find.textContaining('1 estragados'), findsOneWidget);
      expect(find.byIcon(Icons.error), findsWidgets);
    });

    testWidgets('um erro do servidor aparece numa mensagem', (tester) async {
      await pumpScreen(tester);
      final before = api.responder;
      api.responder = (r) async {
        if (r.path.endsWith('/verify')) throw _busy;
        return before(r);
      };
      await openMenu(tester, 'Verificar');
      // O aviso "A verificar…" é escondido: a mensagem de erro aparece logo.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Já está um backup a decorrer'), findsOneWidget);
      expect(find.text('A verificar o backup…'), findsNothing);
      expect(find.text('O backup está bom'), findsNothing);
    });

    testWidgets('sem backups a opção Verificar fica desativada', (
      tester,
    ) async {
      targets = [backupTargetJson(snapshots: 0)];
      await pumpScreen(tester);
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      final item = tester.widget<PopupMenuItem<String>>(
        find.widgetWithText(PopupMenuItem<String>, 'Verificar'),
      );
      expect(item.enabled, isFalse);
    });
  });

  group('horário', () {
    testWidgets('escolher uma hora faz PATCH com scheduleHour', (tester) async {
      await pumpScreen(tester);
      await openMenu(tester, 'Horário');
      await tester.tap(find.text('Todos os dias às 05:00'));
      await tester.pumpAndSettle();
      final patch = api.requests.singleWhere((r) => r.method == 'PATCH');
      expect(patch.path, '/admin/backup/targets/1');
      expect(patch.data, {'scheduleHour': 5});
      // recarrega a lista
      expect(count('GET', '/admin/backup/targets'), 2);
    });

    testWidgets('a hora 00:00 também funciona (zero não é "só à mão")', (
      tester,
    ) async {
      await pumpScreen(tester);
      await openMenu(tester, 'Horário');
      await tester.tap(find.text('Todos os dias às 00:00'));
      await tester.pumpAndSettle();
      expect(api.requests.singleWhere((r) => r.method == 'PATCH').data, {
        'scheduleHour': 0,
      });
    });

    testWidgets('"Só à mão" faz PATCH com scheduleHour null', (tester) async {
      await pumpScreen(tester);
      await openMenu(tester, 'Horário');
      await tester.tap(find.text('Só à mão'));
      await tester.pumpAndSettle();
      final data =
          api.requests.singleWhere((r) => r.method == 'PATCH').data as Map;
      expect(data.containsKey('scheduleHour'), isTrue);
      expect(data['scheduleHour'], isNull);
    });

    testWidgets('fechar o diálogo sem escolher não faz pedido', (tester) async {
      await pumpScreen(tester);
      await openMenu(tester, 'Horário');
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(api.requests.where((r) => r.method == 'PATCH'), isEmpty);
    });

    testWidgets('um erro ao guardar o horário aparece numa mensagem', (
      tester,
    ) async {
      await pumpScreen(tester);
      final before = api.responder;
      api.responder = (r) async {
        if (r.method == 'PATCH') throw _busy;
        return before(r);
      };
      await openMenu(tester, 'Horário');
      await tester.tap(find.text('Todos os dias às 05:00'));
      await tester.pumpAndSettle();
      expect(find.text('Já está um backup a decorrer'), findsOneWidget);
    });
  });

  group('remover', () {
    testWidgets('pede confirmação e depois faz DELETE', (tester) async {
      await pumpScreen(tester);
      await openMenu(tester, 'Remover');
      expect(find.text('Remover "Disco USB"?'), findsOneWidget);
      expect(api.requests.where((r) => r.method == 'DELETE'), isEmpty);
      await tester.tap(find.widgetWithText(FilledButton, 'Remover'));
      await tester.pumpAndSettle();
      final del = api.requests.singleWhere((r) => r.method == 'DELETE');
      expect(del.path, '/admin/backup/targets/1');
      expect(count('GET', '/admin/backup/targets'), 2);
    });

    testWidgets('cancelar não remove nada', (tester) async {
      await pumpScreen(tester);
      await openMenu(tester, 'Remover');
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(api.requests.where((r) => r.method == 'DELETE'), isEmpty);
      expect(find.text('Disco USB'), findsOneWidget);
    });

    testWidgets('depois de remover o destino desaparece da lista', (
      tester,
    ) async {
      await pumpScreen(tester);
      await openMenu(tester, 'Remover');
      targets = [];
      await tester.tap(find.widgetWithText(FilledButton, 'Remover'));
      await tester.pumpAndSettle();
      expect(find.text('Disco USB'), findsNothing);
      expect(find.textContaining('Ainda não há destinos'), findsOneWidget);
    });

    testWidgets('um erro ao remover aparece numa mensagem', (tester) async {
      await pumpScreen(tester);
      final before = api.responder;
      api.responder = (r) async {
        if (r.method == 'DELETE') throw _busy;
        return before(r);
      };
      await openMenu(tester, 'Remover');
      await tester.tap(find.widgetWithText(FilledButton, 'Remover'));
      await tester.pumpAndSettle();
      expect(find.text('Já está um backup a decorrer'), findsOneWidget);
      expect(find.text('Disco USB'), findsOneWidget);
    });

    testWidgets('durante um trabalho a opção Remover fica desativada', (
      tester,
    ) async {
      job = backupJobJson();
      await pumpScreen(tester);
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      final item = tester.widget<PopupMenuItem<String>>(
        find.widgetWithText(PopupMenuItem<String>, 'Remover'),
      );
      expect(item.enabled, isFalse);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await closeScreen(tester);
    });
  });

  test('serverBackupWhen formata dia/mês/ano hora:minuto', () {
    expect(serverBackupWhen(DateTime(2025, 3, 4, 5, 6)), '04/03/2025 05:06');
  });
}
