import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/health/health_repository.dart';
import 'package:meu_cloud/features/health/health_screen.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/health_json.dart';

void main() {
  late FakeApiClient api;
  Map<String, dynamic> report = healthJson();
  Map<String, dynamic> afterCheck = healthJson();

  setUp(() {
    api = FakeApiClient();
    report = healthJson();
    afterCheck = healthJson();
    api.responder = (r) async => r.method == 'POST' ? afterCheck : report;
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: HealthScreen(health: HealthRepository(api))),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('mostra um indicador enquanto carrega', (tester) async {
    final completer = Completer<Map<String, dynamic>>();
    api.responder = (_) => completer.future;
    await tester.pumpWidget(
      MaterialApp(home: HealthScreen(health: HealthRepository(api))),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    completer.complete(report);
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Está tudo bem'), findsOneWidget);
  });

  testWidgets('sem alertas: diz que está tudo bem', (tester) async {
    await pumpScreen(tester);
    expect(find.text('Está tudo bem'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsWidgets);
    expect(find.textContaining(RegExp(r"^[0-9]+ problema")), findsNothing);
    expect(api.requests.single.path, '/admin/health');
  });

  testWidgets('mostra a data da verificação', (tester) async {
    await pumpScreen(tester);
    expect(find.textContaining('Verificado em'), findsOneWidget);
    expect(find.textContaining('/2025'), findsOneWidget);
  });

  testWidgets('com 1 alerta mostra "1 problema" e a mensagem', (tester) async {
    report = healthJson(active: [alertJson('O disco X está quente')]);
    await pumpScreen(tester);
    expect(find.text('1 problema'), findsOneWidget);
    expect(find.text('Está tudo bem'), findsNothing);
    expect(find.text('O disco X está quente'), findsOneWidget);
    expect(find.textContaining('Desde '), findsOneWidget);
  });

  testWidgets('com vários alertas mostra o número e cada mensagem', (
    tester,
  ) async {
    report = healthJson(
      active: [
        alertJson('Primeiro', severity: 'critical'),
        alertJson('Segundo'),
      ],
    );
    await pumpScreen(tester);
    expect(find.text('2 problemas'), findsOneWidget);
    expect(find.text('Primeiro'), findsOneWidget);
    expect(find.text('Segundo'), findsOneWidget);
    expect(find.byIcon(Icons.error), findsWidgets);
  });

  testWidgets('só avisos: não aparece o ícone de erro', (tester) async {
    report = healthJson(active: [alertJson('Só um aviso')]);
    await pumpScreen(tester);
    expect(find.byIcon(Icons.warning_amber_rounded), findsWidgets);
    expect(find.byIcon(Icons.error), findsNothing);
  });

  testWidgets('sem leitura SMART explica como instalar', (tester) async {
    report = healthJson(source: null, disks: []);
    await pumpScreen(tester);
    expect(find.textContaining('smartmontools'), findsOneWidget);
    expect(find.text('Não foi encontrado nenhum disco.'), findsNothing);
  });

  testWidgets('com leitura mas sem discos diz que não encontrou nenhum', (
    tester,
  ) async {
    report = healthJson(disks: []);
    await pumpScreen(tester);
    expect(find.text('Não foi encontrado nenhum disco.'), findsOneWidget);
    expect(find.textContaining('smartmontools'), findsNothing);
  });

  testWidgets('mostra os detalhes de cada disco', (tester) async {
    report = healthJson(
      disks: [
        {
          'name': 'Samsung 980',
          'kind': 'nvme',
          'status': 'warning',
          'sizeBytes': 1024 * 1024 * 1024,
          'temperatureC': 41,
          'powerOnHours': 500,
          'wearPercent': 12,
          'badSectors': 3,
        },
        {'name': 'Disco simples', 'kind': 'unknown', 'status': 'unknown'},
      ],
    );
    await pumpScreen(tester);
    expect(find.text('Discos'), findsOneWidget);
    expect(find.text('Samsung 980'), findsOneWidget);
    expect(
      find.text(
        'NVMe · 1,0 GB · 41 °C · 500 h ligado · 12% gasto · 3 setores estragados',
      ),
      findsOneWidget,
    );
    expect(find.text('Disco simples'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    expect(find.byIcon(Icons.help_outline), findsOneWidget);
  });

  testWidgets('pools ZFS: sem pools não há secção', (tester) async {
    await pumpScreen(tester);
    expect(find.text('Pools ZFS'), findsNothing);
  });

  testWidgets('pools ZFS: mostra nome, estado e capacidade', (tester) async {
    report = healthJson(
      pools: [
        {'name': 'tank', 'state': 'DEGRADED', 'capacityPercent': 85},
      ],
    );
    await pumpScreen(tester);
    expect(find.text('Pools ZFS'), findsOneWidget);
    expect(find.text('tank'), findsOneWidget);
    expect(find.text('DEGRADED · 85% cheio'), findsOneWidget);
  });

  testWidgets('espaço: mostra livre e total e a barra de uso', (tester) async {
    await pumpScreen(tester);
    expect(find.text('Espaço'), findsOneWidget);
    expect(find.text('meu-cloud'), findsOneWidget);
    expect(find.text('600 MB livres de 1000 MB'), findsOneWidget);
    final bars = tester.widgetList<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bars.single.value, closeTo(0.4, 0.001));
  });

  testWidgets('espaço com total 0 não rebenta', (tester) async {
    report = healthJson(
      space: [
        {'name': 'vazio', 'totalBytes': 0, 'freeBytes': 0, 'status': 'unknown'},
      ],
    );
    await pumpScreen(tester);
    expect(find.text('vazio'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('armazenamento indisponível mostra o aviso', (tester) async {
    report = healthJson(storageAvailable: false, space: []);
    await pumpScreen(tester);
    expect(
      find.text('O disco do armazenamento não está disponível.'),
      findsOneWidget,
    );
  });

  testWidgets('armazenamento disponível não mostra o aviso', (tester) async {
    await pumpScreen(tester);
    expect(
      find.text('O disco do armazenamento não está disponível.'),
      findsNothing,
    );
  });

  testWidgets('histórico: sem resolvidos não aparece', (tester) async {
    await pumpScreen(tester);
    expect(find.text('Problemas resolvidos'), findsNothing);
  });

  testWidgets('histórico: com resolvidos abre ao tocar', (tester) async {
    report = healthJson(
      resolved: [
        alertJson('Já passou', resolvedAt: '2025-03-04T09:30:00.000Z'),
      ],
    );
    await pumpScreen(tester);
    expect(find.text('Problemas resolvidos'), findsOneWidget);
    expect(find.text('Já passou'), findsNothing);
    await tester.tap(find.text('Problemas resolvidos'));
    await tester.pumpAndSettle();
    expect(find.text('Já passou'), findsOneWidget);
    expect(find.textContaining('Resolvido em'), findsOneWidget);
  });

  testWidgets('mostra a nota sobre os emails', (tester) async {
    await pumpScreen(tester);
    expect(find.textContaining('manda email aos admins'), findsOneWidget);
  });

  group('verificar agora', () {
    testWidgets('faz POST /admin/health/check e mostra o novo resultado', (
      tester,
    ) async {
      afterCheck = healthJson(active: [alertJson('Apareceu agora')]);
      await pumpScreen(tester);
      expect(find.text('Está tudo bem'), findsOneWidget);

      await tester.tap(find.byTooltip('Verificar agora'));
      await tester.pumpAndSettle();

      expect(api.requests.last.method, 'POST');
      expect(api.requests.last.path, '/admin/health/check');
      expect(find.text('1 problema'), findsOneWidget);
      expect(find.text('Apareceu agora'), findsOneWidget);
    });

    testWidgets('durante a verificação mostra a barra e desativa o botão', (
      tester,
    ) async {
      await pumpScreen(tester);
      final completer = Completer<Map<String, dynamic>>();
      api.responder = (_) => completer.future;

      await tester.tap(find.byTooltip('Verificar agora'));
      await tester.pump();
      // Barra de verificação + barra do espaço.
      expect(find.byType(LinearProgressIndicator), findsNWidgets(2));
      final button = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.refresh),
      );
      expect(button.onPressed, isNull);

      completer.complete(afterCheck);
      await tester.pumpAndSettle();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      final again = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.refresh),
      );
      expect(again.onPressed, isNotNull);
    });

    testWidgets('um erro ao verificar mostra a mensagem e mantém o relatório', (
      tester,
    ) async {
      await pumpScreen(tester);
      api.responder = (_) async => throw const ApiException(
        code: 'X',
        message: 'Falhou a verificação',
        statusCode: 500,
      );
      await tester.tap(find.byTooltip('Verificar agora'));
      await tester.pumpAndSettle();
      expect(find.text('Falhou a verificação'), findsOneWidget);
      expect(find.text('Está tudo bem'), findsOneWidget);
    });
  });

  group('erro ao carregar', () {
    testWidgets('mostra a mensagem do servidor e nenhum relatório', (
      tester,
    ) async {
      api.responder = (_) async => throw const ApiException(
        code: 'FORBIDDEN',
        message: 'Só para administradores',
        statusCode: 403,
      );
      await pumpScreen(tester);
      expect(find.text('Só para administradores'), findsOneWidget);
      expect(find.text('Está tudo bem'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('"verificar agora" depois do erro recupera o ecrã', (
      tester,
    ) async {
      api.responder = (_) async => throw const ApiException(
        code: 'X',
        message: 'Sem ligação',
        statusCode: 500,
      );
      await pumpScreen(tester);
      api.responder = (_) async => healthJson();
      await tester.tap(find.byTooltip('Verificar agora'));
      await tester.pumpAndSettle();
      expect(find.text('Sem ligação'), findsNothing);
      expect(find.text('Está tudo bem'), findsOneWidget);
    });
  });
}
