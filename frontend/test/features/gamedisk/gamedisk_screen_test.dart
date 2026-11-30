import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/gamedisk/gamedisk_repository.dart';
import 'package:meu_cloud/features/gamedisk/gamedisk_screen.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/gamedisk_json.dart';

ApiException _error(String code, String message) =>
    ApiException(code: code, message: message, statusCode: 400);

void main() {
  late FakeApiClient api;
  late Map<String, dynamic> overview;
  ApiException? overviewError;
  ApiException? createError;
  ApiException? deleteError;

  List<RecordedRequest> posts() => [
    for (final r in api.requests)
      if (r.method == 'POST') r,
  ];
  int gets() => api.requests.where((r) => r.method == 'GET').length;

  setUp(() {
    api = FakeApiClient();
    overview = gameOverviewJson();
    overviewError = null;
    createError = null;
    deleteError = null;
    api.responder = (r) async {
      if (r.method == 'GET') {
        if (overviewError != null) throw overviewError!;
        return overview;
      }
      if (r.path.endsWith('/delete')) {
        if (deleteError != null) throw deleteError!;
        return {};
      }
      if (createError != null) throw createError!;
      return {
        'disk': gameDiskJson(),
        'secret': 'segredo12345',
        'addresses': ['192.168.1.10', '10.0.0.5'],
      };
    };
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: GameDiskScreen(games: GameDiskRepository(api))),
    );
    await tester.pumpAndSettle();
  }

  group('estados', () {
    testWidgets('mostra o indicador de carregamento enquanto espera', (
      tester,
    ) async {
      final done = Completer<Map<String, dynamic>>();
      api.responder = (_) => done.future;
      await tester.pumpWidget(
        MaterialApp(home: GameDiskScreen(games: GameDiskRepository(api))),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      done.complete(overview);
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('erro da API aparece no lugar da lista', (tester) async {
      overviewError = _error('FORBIDDEN', 'Sem permissão');
      await pumpScreen(tester);
      expect(find.text('Sem permissão'), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsNothing);
    });

    testWidgets('lista os discos com tamanho, estado e PC', (tester) async {
      await pumpScreen(tester);
      expect(find.text('jogos'), findsOneWidget);
      expect(find.textContaining('500 GB'), findsOneWidget);
      expect(find.textContaining('sem PC ligado'), findsOneWidget);
      expect(
        find.textContaining('só para iqn.1991-05.com.microsoft:o-meu-pc'),
        findsOneWidget,
      );
      expect(find.byType(FloatingActionButton), findsOneWidget);
    });

    testWidgets('disco com PC ligado mostra "PC ligado agora"', (tester) async {
      overview = gameOverviewJson(disks: [gameDiskJson(connected: true)]);
      await pumpScreen(tester);
      expect(find.textContaining('PC ligado agora'), findsOneWidget);
    });

    testWidgets('sem tamanho nem PC mostra só o estado', (tester) async {
      overview = gameOverviewJson(
        disks: [gameDiskJson(sizeBytes: null, initiator: null)],
      );
      await pumpScreen(tester);
      expect(find.text('sem PC ligado'), findsOneWidget);
    });

    testWidgets('sem discos mostra a mensagem de vazio', (tester) async {
      overview = gameOverviewJson(disks: []);
      await pumpScreen(tester);
      expect(find.text('Ainda não há discos de jogos.'), findsOneWidget);
    });

    testWidgets('servidor não Linux mostra o aviso e esconde o botão novo', (
      tester,
    ) async {
      overview = gameOverviewJson(
        supported: false,
        reason: 'platform',
        disks: [],
      );
      await pumpScreen(tester);
      expect(
        find.textContaining('precisa de um servidor Linux'),
        findsOneWidget,
      );
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.text('Ainda não há discos de jogos.'), findsNothing);
    });

    testWidgets('falta o targetcli mostra como instalar', (tester) async {
      overview = gameOverviewJson(
        supported: false,
        reason: 'targetcli',
        disks: [],
      );
      await pumpScreen(tester);
      expect(find.textContaining('targetcli-fb'), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsNothing);
    });

    testWidgets('sem privilégios mostra o aviso e esconde o botão novo', (
      tester,
    ) async {
      overview = gameOverviewJson(privileged: false);
      await pumpScreen(tester);
      expect(
        find.textContaining('tem de correr como administrador'),
        findsOneWidget,
      );
      expect(find.byType(FloatingActionButton), findsNothing);
    });
  });

  group('criar', () {
    Future<void> openDialog(WidgetTester tester) async {
      await pumpScreen(tester);
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
    }

    Finder field(String label) => find.widgetWithText(TextField, label);

    testWidgets('o diálogo traz valores por defeito e o conjunto ZFS', (
      tester,
    ) async {
      await openDialog(tester);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('500'), findsOneWidget);
      expect(find.textContaining('Conjunto ZFS "tank"'), findsOneWidget);
      // com conjunto escolhido não há campo da pasta
      expect(find.text('/srv/jogos'), findsNothing);
    });

    testWidgets('criar com o conjunto envia o pedido e mostra as instruções', (
      tester,
    ) async {
      await openDialog(tester);
      await tester.enterText(
        field('Nome iSCSI do PC'),
        '  iqn.1991-05.com.microsoft:o-meu-pc ',
      );
      await tester.tap(find.text('Criar'));
      await tester.pumpAndSettle();

      final req = posts().single;
      expect(req.path, '/admin/game-disks');
      expect(req.data, {
        'name': 'jogos',
        'sizeGb': 500,
        'initiator': 'iqn.1991-05.com.microsoft:o-meu-pc',
        'backing': {'kind': 'zvol', 'pool': 'tank'},
      });
      expect(find.text('Disco criado: liga-o no PC'), findsOneWidget);
      expect(find.text('segredo12345'), findsOneWidget);
      expect(find.text('192.168.1.10  ·  10.0.0.5'), findsOneWidget);
      expect(find.text('iqn.2026-11.pt.meucloud:jogos'), findsOneWidget);
    });

    testWidgets('fechar as instruções recarrega a lista', (tester) async {
      await openDialog(tester);
      final before = gets();
      await tester.enterText(field('Nome iSCSI do PC'), 'iqn.x.y');
      await tester.tap(find.text('Criar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(gets(), before + 1);
    });

    testWidgets('sem conjuntos ZFS cria num ficheiro numa pasta', (
      tester,
    ) async {
      overview = gameOverviewJson(pools: []);
      await openDialog(tester);
      expect(find.text('/srv/jogos'), findsOneWidget);
      await tester.enterText(field('Nome iSCSI do PC'), 'iqn.x.y');
      await tester.tap(find.text('Criar'));
      await tester.pumpAndSettle();
      expect((posts().single.data as Map)['backing'], {
        'kind': 'file',
        'dir': '/srv/jogos',
      });
    });

    testWidgets('o erro do servidor aparece no diálogo e nada fecha', (
      tester,
    ) async {
      createError = _error(
        'GAMEDISK_EXISTS',
        'Já existe um disco com esse nome',
      );
      await openDialog(tester);
      await tester.enterText(field('Nome iSCSI do PC'), 'iqn.x.y');
      await tester.tap(find.text('Criar'));
      await tester.pumpAndSettle();
      expect(find.text('Já existe um disco com esse nome'), findsOneWidget);
      expect(find.text('Disco criado: liga-o no PC'), findsNothing);
      // o botão volta a ficar utilizável
      expect(find.text('Criar'), findsOneWidget);
    });

    testWidgets('tamanho que não é número envia 0 (o servidor recusa)', (
      tester,
    ) async {
      createError = _error('VALIDATION_ERROR', 'Tamanho inválido');
      await openDialog(tester);
      await tester.enterText(field('Tamanho (GB)'), 'abc');
      await tester.tap(find.text('Criar'));
      await tester.pumpAndSettle();
      expect((posts().single.data as Map)['sizeGb'], 0);
      expect(find.text('Tamanho inválido'), findsOneWidget);
    });

    testWidgets('cancelar fecha o diálogo sem pedidos', (tester) async {
      await openDialog(tester);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(posts(), isEmpty);
    });
  });

  group('apagar', () {
    Future<void> openDelete(WidgetTester tester) async {
      await pumpScreen(tester);
      await tester.tap(find.byTooltip('Apagar'));
      await tester.pumpAndSettle();
    }

    Finder deleteButton() => find.widgetWithText(FilledButton, 'Apagar');
    Finder typed() => find.widgetWithText(TextField, 'Nome do conjunto');
    Finder password() => find.widgetWithText(TextField, 'A tua password');
    bool enabled(WidgetTester tester) =>
        tester.widget<FilledButton>(deleteButton()).onPressed != null;

    testWidgets('o botão só ativa com o nome certo e a password', (
      tester,
    ) async {
      await openDelete(tester);
      expect(find.text('Apagar "jogos"?'), findsOneWidget);
      expect(enabled(tester), isFalse);

      await tester.enterText(typed(), 'jogo');
      await tester.enterText(password(), 'pass');
      await tester.pump();
      expect(enabled(tester), isFalse);

      await tester.enterText(typed(), 'jogos');
      await tester.pump();
      expect(enabled(tester), isTrue);
    });

    testWidgets('nome certo mas sem password mantém o botão desativado', (
      tester,
    ) async {
      await openDelete(tester);
      await tester.enterText(typed(), 'jogos');
      await tester.pump();
      expect(enabled(tester), isFalse);
    });

    testWidgets('confirmar envia o pedido e recarrega a lista', (tester) async {
      await openDelete(tester);
      final before = gets();
      await tester.enterText(typed(), 'jogos');
      await tester.enterText(password(), 'minha-pass');
      await tester.pump();
      await tester.tap(deleteButton());
      await tester.pumpAndSettle();

      final req = posts().single;
      expect(req.path, '/admin/game-disks/jogos/delete');
      expect(req.data, {'confirmName': 'jogos', 'password': 'minha-pass'});
      expect(gets(), before + 1);
    });

    testWidgets('erro ao apagar mostra a mensagem numa snackbar', (
      tester,
    ) async {
      deleteError = _error('GAMEDISK_IN_USE', 'O PC está ligado a este disco');
      await openDelete(tester);
      await tester.enterText(typed(), 'jogos');
      await tester.enterText(password(), 'x');
      await tester.pump();
      await tester.tap(deleteButton());
      await tester.pumpAndSettle();
      expect(
        find.text('Não foi possível apagar: O PC está ligado a este disco'),
        findsOneWidget,
      );
    });

    testWidgets('cancelar não faz pedidos', (tester) async {
      await openDelete(tester);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(posts(), isEmpty);
      expect(find.byType(AlertDialog), findsNothing);
    });
  });
}
