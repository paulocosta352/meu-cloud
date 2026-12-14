import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/updates/updates_repository.dart';
import 'package:meu_cloud/features/updates/updates_screen.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/updates_json.dart';

void main() {
  late FakeApiClient api;
  Map<String, dynamic> status = updatesJson();

  setUp(() {
    api = FakeApiClient();
    status = updatesJson();
    api.responder = (_) async => status;
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: UpdatesScreen(updates: UpdatesRepository(api))),
    );
    await tester.pumpAndSettle();
  }

  List<RecordedRequest> posts(String suffix) => api.requests
      .where((r) => r.method == 'POST' && r.path.endsWith(suffix))
      .toList();

  testWidgets('mostra um indicador enquanto carrega', (tester) async {
    final completer = Completer<Map<String, dynamic>>();
    api.responder = (_) => completer.future;
    await tester.pumpWidget(
      MaterialApp(home: UpdatesScreen(updates: UpdatesRepository(api))),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    completer.complete(status);
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('atualizado: mostra a versão instalada e "atualizado"', (
    tester,
  ) async {
    await pumpScreen(tester);
    expect(find.text('O servidor está atualizado'), findsOneWidget);
    expect(find.textContaining('Versão instalada: 0.2.0'), findsOneWidget);
    expect(find.text('Atualizar agora'), findsNothing);
  });

  testWidgets('com versão nova mostra a atual, a nova e o botão', (
    tester,
  ) async {
    status = updatesJson(latest: '0.3.0', notes: 'Corrige coisas');
    await pumpScreen(tester);
    expect(find.text('Há uma versão nova: 0.3.0'), findsOneWidget);
    expect(find.textContaining('Versão instalada: 0.2.0'), findsOneWidget);
    expect(find.text('Corrige coisas'), findsOneWidget);
    expect(find.text('Atualizar agora'), findsOneWidget);
  });

  testWidgets('já verificado: só lê o estado, não procura', (tester) async {
    await pumpScreen(tester);
    expect(api.requests.single.method, 'GET');
    expect(posts('/check'), isEmpty);
  });

  testWidgets('nunca verificado: procura logo ao abrir', (tester) async {
    status = updatesJson(checkedAt: null);
    await pumpScreen(tester);
    expect(posts('/check'), hasLength(1));
  });

  testWidgets('o botão "Procurar atualizações" chama check', (tester) async {
    await pumpScreen(tester);
    status = updatesJson(latest: '0.4.0');
    await tester.tap(find.byTooltip('Procurar atualizações'));
    await tester.pumpAndSettle();
    expect(posts('/check'), hasLength(1));
    expect(find.text('Há uma versão nova: 0.4.0'), findsOneWidget);
  });

  testWidgets('instalar pede confirmação e cancelar não instala', (
    tester,
  ) async {
    status = updatesJson(latest: '0.3.0');
    await pumpScreen(tester);
    await tester.tap(find.text('Atualizar agora'));
    await tester.pumpAndSettle();
    expect(find.text('Atualizar para a versão 0.3.0?'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(posts('/install'), isEmpty);
  });

  testWidgets('confirmar a instalação chama install e mostra o progresso', (
    tester,
  ) async {
    status = updatesJson(latest: '0.3.0');
    await pumpScreen(tester);
    status = updatesJson(latest: '0.3.0', state: 'installing');
    await tester.tap(find.text('Atualizar agora'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Atualizar agora'),
      ),
    );
    await tester.pumpAndSettle();
    expect(posts('/install'), hasLength(1));
    expect(find.textContaining('A instalar a atualização'), findsOneWidget);
    expect(find.text('Atualizar agora'), findsNothing);
  });

  testWidgets('servidor sem instalador oficial: sem botão, só instruções', (
    tester,
  ) async {
    status = updatesJson(latest: '0.3.0', canInstall: false);
    await pumpScreen(tester);
    expect(find.text('Atualizar agora'), findsNothing);
    expect(find.textContaining('instalador oficial'), findsWidgets);
    final sw = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
    expect(sw.onChanged, isNull);
  });

  testWidgets('erro da API ao carregar mostra a mensagem', (tester) async {
    api.responder = (_) async => throw const ApiException(
      code: 'UPDATE_CHECK_FAILED',
      message: 'Não foi possível procurar',
      statusCode: 502,
    );
    await pumpScreen(tester);
    expect(find.text('Não foi possível procurar'), findsOneWidget);
  });

  testWidgets('erro ao procurar mostra a mensagem e mantém o estado', (
    tester,
  ) async {
    await pumpScreen(tester);
    api.responder = (_) async => throw const ApiException(
      code: 'UPDATE_CHECK_FAILED',
      message: 'Sem ligação ao GitHub',
      statusCode: 502,
    );
    await tester.tap(find.byTooltip('Procurar atualizações'));
    await tester.pumpAndSettle();
    expect(find.text('Sem ligação ao GitHub'), findsOneWidget);
    expect(find.text('O servidor está atualizado'), findsOneWidget);
  });

  testWidgets('estado "failed" mostra que a última tentativa falhou', (
    tester,
  ) async {
    status = updatesJson(state: 'failed');
    await pumpScreen(tester);
    expect(find.textContaining('A última tentativa falhou'), findsOneWidget);
  });

  testWidgets('o interruptor automático chama settings com auto: true', (
    tester,
  ) async {
    await pumpScreen(tester);
    status = updatesJson(auto: true);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    final put = api.requests.singleWhere((r) => r.method == 'PUT');
    expect(put.path, '/admin/updates/settings');
    expect(put.data, {'auto': true});
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
  });

  testWidgets('desligar o interruptor envia auto: false', (tester) async {
    status = updatesJson(auto: true);
    await pumpScreen(tester);
    status = updatesJson(auto: false);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(api.requests.singleWhere((r) => r.method == 'PUT').data, {
      'auto': false,
    });
  });

  testWidgets('a instalar: o botão de procurar fica desativado', (
    tester,
  ) async {
    status = updatesJson(latest: '0.3.0', state: 'installing');
    await pumpScreen(tester);
    final button = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.refresh),
    );
    expect(button.onPressed, isNull);
  });
}
