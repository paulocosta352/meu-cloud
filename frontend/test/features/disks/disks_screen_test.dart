import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/disks/disks_repository.dart';
import 'package:meu_cloud/features/disks/disks_screen.dart';
import 'package:meu_cloud/features/storage/migration_screen.dart';
import 'package:meu_cloud/features/storage/storage_repository.dart';

import '../../helpers/disks_json.dart';
import '../../helpers/fake_api_client.dart';

ApiException _error(String code, String message) =>
    ApiException(code: code, message: message, statusCode: 400);

void main() {
  late FakeApiClient api;
  late Map<String, dynamic> overview;
  late Map<String, dynamic>? job;
  late Map<String, dynamic> plan;
  ApiException? overviewError;
  ApiException? planError;
  ApiException? createError;
  ApiException? useError;

  List<RecordedRequest> posted(String path) => [
    for (final r in api.requests)
      if (r.method == 'POST' && r.path == path) r,
  ];
  int gets(String path) =>
      api.requests.where((r) => r.method == 'GET' && r.path == path).length;

  setUp(() {
    api = FakeApiClient();
    overview = overviewJson();
    job = null;
    plan = planJson();
    overviewError = null;
    planError = null;
    createError = null;
    useError = null;
    api.responder = (r) async {
      switch ('${r.method} ${r.path}') {
        case 'GET /admin/disks':
          if (overviewError != null) throw overviewError!;
          return overview;
        case 'GET /admin/disks/job':
          return {'job': job};
        case 'POST /admin/disks/plan':
          if (planError != null) throw planError!;
          return plan;
        case 'POST /admin/disks/create':
          if (createError != null) throw createError!;
          job = jobJson();
          return job!;
        case 'POST /admin/disks/job/dismiss':
          job = null;
          return {};
        case 'POST /admin/disks/job/use':
          if (useError != null) throw useError!;
          return {};
        // ecrã "Mudar de disco" (abre depois de "Usar para o meu-cloud")
        case 'GET /admin/storage/disks':
          return {
            'current': '/mnt/a/MeuCloud',
            'fixedByEnv': false,
            'disks': [],
          };
        case 'GET /admin/storage/migration':
          return {'state': 'idle'};
      }
      return {};
    };
  });

  Future<void> pumpScreen(
    WidgetTester tester, {
    Duration pollEvery = const Duration(milliseconds: 50),
    bool settle = true,
  }) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: DisksScreen(
          disks: DisksRepository(api),
          storage: StorageRepository(api),
          pollEvery: pollEvery,
        ),
      ),
    );
    // Com um trabalho a correr a barra de progresso nunca "assenta".
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump();
    }
  }

  /// Desmonta o ecrã (cancela o polling) antes de o teste acabar.
  Future<void> disposeScreen(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
  }

  Finder tile(String model) => find.widgetWithText(CheckboxListTile, model);

  Future<void> pick(WidgetTester tester, List<String> models) async {
    for (final m in models) {
      await tester.tap(tile(m));
      await tester.pumpAndSettle();
    }
  }

  Finder reviewButton() => find.ancestor(
    of: find.text('Rever o plano'),
    matching: find.bySubtype<FilledButton>(),
  );
  VoidCallback? reviewAction(WidgetTester tester) =>
      tester.widget<FilledButton>(reviewButton()).onPressed;

  Map<String, dynamic> freeDisks(int n, {String platform = 'linux'}) =>
      overviewJson(
        platform: platform,
        disks: [
          for (var i = 0; i < n; i++)
            diskJson(
              '/dev/sd${String.fromCharCode(98 + i)}',
              model: 'D${i + 1}',
            ),
        ],
      );

  group('estimate', () {
    test('sem discos dá zero', () {
      expect(estimate('linux', PoolLayout.mirror, []), (0, 0));
    });

    test('um disco: o seu tamanho e nenhuma avaria', () {
      expect(estimate('linux', PoolLayout.single, [100]), (100, 0));
    });

    test('espelho Linux/macOS: o mais pequeno, aguenta n-1', () {
      expect(estimate('linux', PoolLayout.mirror, [100, 200]), (100, 1));
      expect(estimate('darwin', PoolLayout.mirror, [200, 200, 100]), (100, 2));
    });

    test('espelho no Windows: n*mais pequeno/2, aguenta 1', () {
      expect(estimate('win32', PoolLayout.mirror, [100, 100, 100]), (150, 1));
    });

    test('paridade e paridade dupla', () {
      expect(estimate('linux', PoolLayout.parity, [100, 100, 300]), (200, 1));
      expect(estimate('linux', PoolLayout.parity2, [100, 200, 200, 200]), (
        200,
        2,
      ));
    });
  });

  group('carregamento e erros', () {
    testWidgets('mostra um indicador enquanto carrega', (tester) async {
      final completer = Completer<Map<String, dynamic>>();
      api.responder = (_) => completer.future;
      await tester.pumpWidget(
        MaterialApp(
          home: DisksScreen(
            disks: DisksRepository(api),
            storage: StorageRepository(api),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Discos e redundância'), findsOneWidget);
    });

    testWidgets('mostra o erro do servidor quando não consegue carregar', (
      tester,
    ) async {
      overviewError = _error('X', 'Sem permissão para ver os discos');
      await pumpScreen(tester);
      expect(find.text('Sem permissão para ver os discos'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(CheckboxListTile), findsNothing);
    });

    testWidgets('lista os discos físicos', (tester) async {
      await pumpScreen(tester);
      expect(find.text('Discos físicos'), findsOneWidget);
      for (final m in ['Sistema', 'Disco B', 'Disco C', 'Disco D']) {
        expect(find.text(m), findsOneWidget);
      }
      expect(find.textContaining('n.º série SN-sdb'), findsOneWidget);
      expect(find.textContaining('HDD'), findsWidgets);
    });

    testWidgets('o botão de atualizar volta a pedir os discos', (tester) async {
      await pumpScreen(tester);
      expect(gets('/admin/disks'), 1);
      await tester.tap(find.byTooltip('Atualizar'));
      await tester.pumpAndSettle();
      expect(gets('/admin/disks'), 2);
    });

    testWidgets('um disco escolhido que ficou bloqueado sai da escolha', (
      tester,
    ) async {
      await pumpScreen(tester);
      await pick(tester, ['Disco B']);
      expect(find.textContaining('Conjunto novo com 1 disco'), findsOneWidget);
      overview = overviewJson(
        disks: [
          diskJson('/dev/sdb', model: 'Disco B', blocked: 'mounted'),
          diskJson('/dev/sdc', model: 'Disco C'),
        ],
      );
      await tester.tap(find.byTooltip('Atualizar'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Conjunto novo'), findsNothing);
    });
  });

  group('avisos e conjuntos existentes', () {
    testWidgets('servidor sem privilégios mostra o aviso e bloqueia o botão', (
      tester,
    ) async {
      overview = overviewJson(privileged: false);
      await pumpScreen(tester);
      expect(
        find.textContaining('tem de correr como administrador'),
        findsOneWidget,
      );
      await pick(tester, ['Disco B', 'Disco C']);
      expect(reviewAction(tester), isNull);
    });

    testWidgets('com privilégios não mostra o aviso', (tester) async {
      await pumpScreen(tester);
      expect(
        find.textContaining('tem de correr como administrador'),
        findsNothing,
      );
    });

    testWidgets('ZFS em falta mostra o aviso com a instalação', (tester) async {
      overview = overviewJson(missingTool: 'zfs');
      await pumpScreen(tester);
      expect(find.textContaining('zfsutils-linux'), findsOneWidget);
    });

    testWidgets('sem ferramenta em falta não mostra o aviso do ZFS', (
      tester,
    ) async {
      await pumpScreen(tester);
      expect(find.textContaining('zfsutils-linux'), findsNothing);
    });

    testWidgets(
      'mostra os conjuntos existentes com estado, tamanho e montagem',
      (tester) async {
        overview = overviewJson(
          pools: [
            {
              'name': 'tank',
              'health': 'ONLINE',
              'sizeBytes': 2 * tib,
              'mount': '/srv/tank',
            },
            {
              'name': 'velho',
              'health': 'DEGRADED',
              'sizeBytes': null,
              'mount': null,
            },
          ],
        );
        await pumpScreen(tester);
        expect(find.text('Conjuntos existentes'), findsOneWidget);
        expect(find.text('tank'), findsOneWidget);
        expect(find.textContaining('ONLINE'), findsOneWidget);
        expect(find.textContaining('/srv/tank'), findsOneWidget);
        expect(find.text('velho'), findsOneWidget);
        expect(find.text('DEGRADED'), findsOneWidget);
      },
    );

    testWidgets('sem conjuntos não mostra a secção', (tester) async {
      await pumpScreen(tester);
      expect(find.text('Conjuntos existentes'), findsNothing);
    });
  });

  group('escolha de discos', () {
    testWidgets('discos bloqueados não se escolhem e mostram a razão', (
      tester,
    ) async {
      overview = overviewJson(
        disks: [
          diskJson('/dev/sda', model: 'Sistema', blocked: 'system'),
          diskJson('/dev/sdb', model: 'Montado', blocked: 'mounted'),
          diskJson('/dev/sdc', model: 'Em conjunto', blocked: 'pool'),
          diskJson('/dev/sdd', model: 'Estranho', blocked: 'unsupported'),
          diskJson('/dev/sde', model: 'Livre'),
        ],
      );
      await pumpScreen(tester);
      for (final m in ['Sistema', 'Montado', 'Em conjunto', 'Estranho']) {
        expect(tester.widget<CheckboxListTile>(tile(m)).onChanged, isNull);
        await tester.tap(tile(m), warnIfMissed: false);
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('Conjunto novo'), findsNothing);
      expect(find.text('Disco do sistema: nunca se apaga.'), findsOneWidget);
      expect(
        find.text('Em uso (montado): não se pode apagar.'),
        findsOneWidget,
      );
      expect(
        find.text('Já faz parte de um conjunto de discos.'),
        findsOneWidget,
      );
      expect(find.text('Não se pode usar.'), findsOneWidget);
      expect(
        tester.widget<CheckboxListTile>(tile('Livre')).onChanged,
        isNotNull,
      );
    });

    testWidgets('escolher e desmarcar um disco mostra e esconde o criador', (
      tester,
    ) async {
      await pumpScreen(tester);
      expect(find.textContaining('Conjunto novo'), findsNothing);
      await pick(tester, ['Disco B']);
      expect(find.text('Conjunto novo com 1 disco'), findsOneWidget);
      await pick(tester, ['Disco B']);
      expect(find.textContaining('Conjunto novo'), findsNothing);
    });

    testWidgets('com 2 discos: "Espelho" escolhido e a estimativa', (
      tester,
    ) async {
      await pumpScreen(tester);
      await pick(tester, ['Disco B', 'Disco C']);
      expect(find.text('Conjunto novo com 2 discos'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Espelho'), findsOneWidget);
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Espelho'))
            .selected,
        isTrue,
      );
      expect(
        find.textContaining('Espaço útil: cerca de 2,0 TB'),
        findsOneWidget,
      );
      expect(
        find.textContaining('aguenta a avaria de 1 disco'),
        findsOneWidget,
      );
      expect(find.textContaining('Sem redundância'), findsNothing);
    });

    testWidgets('com 1 disco: "Um disco" e o aviso de falta de redundância', (
      tester,
    ) async {
      await pumpScreen(tester);
      await pick(tester, ['Disco B']);
      expect(
        find.widgetWithText(ChoiceChip, 'Um disco (sem redundância)'),
        findsOneWidget,
      );
      expect(find.textContaining('nenhuma avaria'), findsOneWidget);
      expect(
        find.textContaining('Sem redundância: se o disco avariar'),
        findsOneWidget,
      );
    });

    testWidgets('tamanhos diferentes mostram o aviso (e iguais não)', (
      tester,
    ) async {
      await pumpScreen(tester);
      await pick(tester, ['Disco B', 'Disco C']);
      expect(find.textContaining('tamanhos diferentes'), findsNothing);
      await pick(tester, ['Disco C', 'Disco D']);
      expect(find.textContaining('tamanhos diferentes'), findsOneWidget);
      // o espaço útil é o do mais pequeno (1 TB)
      expect(
        find.textContaining('Espaço útil: cerca de 1,0 TB'),
        findsOneWidget,
      );
    });

    testWidgets('um só disco com tamanhos "diferentes" não dá o aviso', (
      tester,
    ) async {
      await pumpScreen(tester);
      await pick(tester, ['Disco D']);
      expect(find.textContaining('tamanhos diferentes'), findsNothing);
    });

    testWidgets(
      'Linux: 3 discos dão espelho e paridade; 4 dão também paridade dupla',
      (tester) async {
        overview = freeDisks(4);
        await pumpScreen(tester);
        await pick(tester, ['D1', 'D2', 'D3']);
        expect(find.widgetWithText(ChoiceChip, 'Espelho'), findsOneWidget);
        expect(find.widgetWithText(ChoiceChip, 'Paridade'), findsOneWidget);
        expect(find.widgetWithText(ChoiceChip, 'Paridade dupla'), findsNothing);
        await pick(tester, ['D4']);
        expect(
          find.widgetWithText(ChoiceChip, 'Paridade dupla'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Windows: 4 discos dão espelho e paridade, sem paridade dupla',
      (tester) async {
        overview = freeDisks(4, platform: 'win32');
        await pumpScreen(tester);
        await pick(tester, ['D1', 'D2', 'D3', 'D4']);
        expect(find.widgetWithText(ChoiceChip, 'Paridade'), findsOneWidget);
        expect(find.widgetWithText(ChoiceChip, 'Paridade dupla'), findsNothing);
      },
    );

    testWidgets('macOS: 3 discos só dão espelho', (tester) async {
      overview = freeDisks(3, platform: 'darwin');
      await pumpScreen(tester);
      await pick(tester, ['D1', 'D2', 'D3']);
      expect(find.widgetWithText(ChoiceChip, 'Espelho'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Paridade'), findsNothing);
    });

    testWidgets('escolher outro tipo muda a estimativa', (tester) async {
      overview = freeDisks(3);
      await pumpScreen(tester);
      await pick(tester, ['D1', 'D2', 'D3']);
      expect(
        find.textContaining('aguenta a avaria de 2 discos'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(ChoiceChip, 'Paridade'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Espaço útil: cerca de 4,0 TB'),
        findsOneWidget,
      );
      expect(
        find.textContaining('aguenta a avaria de 1 disco'),
        findsOneWidget,
      );
    });

    testWidgets(
      'o tipo escolhido muda para outro possível quando deixa de existir',
      (tester) async {
        overview = freeDisks(3);
        await pumpScreen(tester);
        await pick(tester, ['D1', 'D2', 'D3']);
        await tester.tap(find.widgetWithText(ChoiceChip, 'Paridade'));
        await tester.pumpAndSettle();
        await pick(tester, ['D3']); // ficam 2: paridade já não existe
        expect(find.widgetWithText(ChoiceChip, 'Paridade'), findsNothing);
        expect(
          tester
              .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Espelho'))
              .selected,
          isTrue,
        );
      },
    );
  });

  group('disco com dados', () {
    setUp(() {
      overview = overviewJson(
        disks: [
          diskJson(
            '/dev/sde',
            model: 'Antigo',
            hasData: true,
            partitions: [partitionJson()],
          ),
          diskJson('/dev/sdf', model: 'Novo'),
        ],
      );
    });

    testWidgets('mostra o aviso de que tem dados, com as partições', (
      tester,
    ) async {
      await pumpScreen(tester);
      expect(
        find.textContaining('Tem dados: Fotos ext4 1,0 GB'),
        findsOneWidget,
      );
    });

    testWidgets('só pede a confirmação depois de o disco ser escolhido', (
      tester,
    ) async {
      await pumpScreen(tester);
      expect(find.textContaining('Sei que Antigo tem dados'), findsNothing);
      await pick(tester, ['Antigo']);
      expect(find.textContaining('Sei que Antigo tem dados'), findsOneWidget);
    });

    testWidgets('"Rever o plano" fica desativado até marcar a confirmação', (
      tester,
    ) async {
      await pumpScreen(tester);
      await pick(tester, ['Antigo', 'Novo']);
      expect(reviewAction(tester), isNull);
      expect(
        find.textContaining('discos com dados por confirmar'),
        findsOneWidget,
      );
      await tester.tap(
        find.widgetWithText(
          CheckboxListTile,
          'Sei que Antigo tem dados e quero apagá-los',
        ),
      );
      await tester.pumpAndSettle();
      expect(reviewAction(tester), isNotNull);
      expect(
        find.textContaining('discos com dados por confirmar'),
        findsNothing,
      );
    });

    testWidgets('desmarcar a confirmação volta a desativar o botão', (
      tester,
    ) async {
      await pumpScreen(tester);
      await pick(tester, ['Antigo', 'Novo']);
      final confirm = find.widgetWithText(
        CheckboxListTile,
        'Sei que Antigo tem dados e quero apagá-los',
      );
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(reviewAction(tester), isNull);
    });

    testWidgets('desmarcar o disco apaga a sua confirmação', (tester) async {
      await pumpScreen(tester);
      await pick(tester, ['Antigo', 'Novo']);
      await tester.tap(
        find.widgetWithText(
          CheckboxListTile,
          'Sei que Antigo tem dados e quero apagá-los',
        ),
      );
      await tester.pumpAndSettle();
      await pick(tester, ['Antigo']); // desmarca
      await pick(tester, ['Antigo']); // volta a marcar
      expect(reviewAction(tester), isNull);
    });

    testWidgets('o pedido de plano leva o disco confirmado em "wipe"', (
      tester,
    ) async {
      await pumpScreen(tester);
      await pick(tester, ['Antigo', 'Novo']);
      await tester.tap(
        find.widgetWithText(
          CheckboxListTile,
          'Sei que Antigo tem dados e quero apagá-los',
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rever o plano'));
      await tester.pumpAndSettle();
      expect(posted('/admin/disks/plan').single.data, {
        'diskIds': ['/dev/sde', '/dev/sdf'],
        'layout': 'mirror',
        'name': 'meucloud',
        'wipe': ['/dev/sde'],
      });
    });
  });

  group('rever, confirmar e criar', () {
    Future<void> toPlan(WidgetTester tester) async {
      await pumpScreen(tester);
      await pick(tester, ['Disco B', 'Disco C']);
      await tester.tap(find.text('Rever o plano'));
      await tester.pumpAndSettle();
    }

    Finder dialogField(bool first) {
      final fields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      return first ? fields.first : fields.last;
    }

    VoidCallback? eraseAction(WidgetTester tester) => tester
        .widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Apagar e criar'),
        )
        .onPressed;

    testWidgets('pede o plano com os discos, o tipo e o nome', (tester) async {
      await pumpScreen(tester);
      await pick(tester, ['Disco B', 'Disco C']);
      await tester.enterText(
        find.widgetWithText(TextField, 'meucloud'),
        '  tank ',
      );
      await tester.tap(find.text('Rever o plano'));
      await tester.pumpAndSettle();
      expect(posted('/admin/disks/plan').single.data, {
        'diskIds': ['/dev/sdb', '/dev/sdc'],
        'layout': 'mirror',
        'name': 'tank',
        'wipe': <String>[],
      });
    });

    testWidgets(
      'o ecrã do plano mostra o que se apaga, o resumo e os comandos',
      (tester) async {
        plan = planJson(
          disks: [
            diskJson('/dev/sdb', model: 'Disco B'),
            diskJson('/dev/sdc', model: 'Disco C', hasData: true),
          ],
          commands: ['wipefs -a /dev/sdc', 'zpool create meucloud mirror'],
        );
        await toPlan(tester);
        expect(find.text('Plano'), findsOneWidget);
        expect(
          find.textContaining('Estes 2 discos vão ser APAGADOS'),
          findsOneWidget,
        );
        expect(find.text('Disco B'), findsOneWidget);
        expect(find.textContaining('/dev/sdc'), findsWidgets);
        expect(
          find.textContaining('os dados que tem perdem-se'),
          findsOneWidget,
        );
        expect(find.textContaining('Espaço útil: 2,0 TB'), findsOneWidget);
        expect(find.text('Fica em /srv/meucloud'), findsOneWidget);
        expect(find.text('Comandos que vão correr'), findsOneWidget);
        expect(find.text('wipefs -a /dev/sdc'), findsOneWidget);
        expect(find.text('zpool create meucloud mirror'), findsOneWidget);
        expect(posted('/admin/disks/create'), isEmpty);
      },
    );

    testWidgets('Windows: sem ponto de montagem não mostra "Fica em"', (
      tester,
    ) async {
      plan = planJson(mount: null);
      await toPlan(tester);
      expect(find.textContaining('Fica em'), findsNothing);
    });

    testWidgets('um disco no plano usa o singular', (tester) async {
      plan = planJson(
        disks: [diskJson('/dev/sdb')],
        layout: 'single',
        tolerates: 0,
      );
      await toPlan(tester);
      expect(
        find.text(
          'Este disco vai ser APAGADO. Tudo o que lá estiver perde-se.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('cancelar no ecrã do plano não cria nada', (tester) async {
      await toPlan(tester);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(find.text('Plano'), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(posted('/admin/disks/create'), isEmpty);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('voltar atrás no ecrã do plano também não cria nada', (
      tester,
    ) async {
      await toPlan(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(posted('/admin/disks/create'), isEmpty);
    });

    testWidgets('Continuar abre o diálogo com o botão desativado', (
      tester,
    ) async {
      await toPlan(tester);
      await tester.tap(find.text('Continuar (vai apagar)'));
      await tester.pumpAndSettle();
      expect(find.text('Apagar os discos?'), findsOneWidget);
      expect(eraseAction(tester), isNull);
      expect(posted('/admin/disks/create'), isEmpty);
    });

    testWidgets('o botão só ativa com o nome certo E a password', (
      tester,
    ) async {
      await toPlan(tester);
      await tester.tap(find.text('Continuar (vai apagar)'));
      await tester.pumpAndSettle();
      await tester.enterText(dialogField(true), 'outro');
      await tester.enterText(dialogField(false), 'segredo');
      await tester.pump();
      expect(eraseAction(tester), isNull, reason: 'nome errado');
      await tester.enterText(dialogField(true), 'meucloud');
      await tester.enterText(dialogField(false), '');
      await tester.pump();
      expect(eraseAction(tester), isNull, reason: 'sem password');
      await tester.enterText(dialogField(false), 'segredo');
      await tester.pump();
      expect(eraseAction(tester), isNotNull);
    });

    testWidgets('a password escreve-se escondida', (tester) async {
      await toPlan(tester);
      await tester.tap(find.text('Continuar (vai apagar)'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(dialogField(false)).obscureText, isTrue);
    });

    testWidgets('cancelar no diálogo não cria nada', (tester) async {
      await toPlan(tester);
      await tester.tap(find.text('Continuar (vai apagar)'));
      await tester.pumpAndSettle();
      await tester.enterText(dialogField(true), 'meucloud');
      await tester.enterText(dialogField(false), 'segredo');
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Cancelar'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(posted('/admin/disks/create'), isEmpty);
    });

    testWidgets('confirmar cria com o plano, o nome e a password', (
      tester,
    ) async {
      await toPlan(tester);
      await tester.tap(find.text('Continuar (vai apagar)'));
      await tester.pumpAndSettle();
      await tester.enterText(dialogField(true), ' meucloud ');
      await tester.enterText(dialogField(false), 'segredo');
      await tester.pump();
      await tester.tap(find.text('Apagar e criar'));
      await tester.pump();
      await tester.pump();
      expect(posted('/admin/disks/create').single.data, {
        'planId': 'abcdef0123456789abcdef0123456789',
        'confirmName': 'meucloud',
        'password': 'segredo',
      });
      expect(find.text('A criar o conjunto de discos…'), findsOneWidget);
      expect(find.text('A criar "meucloud"…'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      // a escolha limpa-se
      expect(find.textContaining('Conjunto novo'), findsNothing);
      await disposeScreen(tester);
    });

    testWidgets('erro ao pedir o plano aparece e não abre o ecrã do plano', (
      tester,
    ) async {
      planError = _error(
        'DISKS_NOT_ALLOWED',
        'O disco Disco B não se pode usar',
      );
      await pumpScreen(tester);
      await pick(tester, ['Disco B', 'Disco C']);
      await tester.tap(find.text('Rever o plano'));
      await tester.pumpAndSettle();
      expect(find.text('O disco Disco B não se pode usar'), findsOneWidget);
      expect(find.text('Plano'), findsNothing);
      expect(
        reviewAction(tester),
        isNotNull,
        reason: 'o botão volta a ficar livre',
      );
    });

    testWidgets('erro de password ao criar aparece no ecrã', (tester) async {
      createError = _error('DISKS_WRONG_PASSWORD', 'Password errada');
      await toPlan(tester);
      await tester.tap(find.text('Continuar (vai apagar)'));
      await tester.pumpAndSettle();
      await tester.enterText(dialogField(true), 'meucloud');
      await tester.enterText(dialogField(false), 'errada');
      await tester.pump();
      await tester.tap(find.text('Apagar e criar'));
      await tester.pumpAndSettle();
      expect(find.text('Password errada'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      // a escolha mantém-se para tentar de novo
      expect(find.text('Conjunto novo com 2 discos'), findsOneWidget);
    });
  });

  group('trabalho de criação', () {
    testWidgets('a correr: mostra progresso e bloqueia a escolha de discos', (
      tester,
    ) async {
      job = jobJson(
        log: [logEntryJson(label: 'Passo 1', command: 'cmd um')],
      );
      await pumpScreen(tester, settle: false);
      expect(find.text('A criar "meucloud"…'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.text('Passo 1'), findsOneWidget);
      expect(find.text('cmd um'), findsOneWidget);
      expect(
        tester.widget<CheckboxListTile>(tile('Disco B')).onChanged,
        isNull,
      );
      expect(find.text('Usar para o meu-cloud'), findsNothing);
      expect(find.text('Fechar'), findsNothing);
      await disposeScreen(tester);
    });

    testWidgets('faz polling até acabar e depois mostra o resultado e o log', (
      tester,
    ) async {
      job = jobJson();
      await pumpScreen(tester, settle: false);
      expect(find.text('Usar para o meu-cloud'), findsNothing);
      job = jobJson(
        state: 'done',
        mount: '/srv/meucloud',
        log: [logEntryJson(label: 'Criar o pool', command: 'zpool create x')],
      );
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pumpAndSettle();
      expect(find.text('"meucloud" criado em /srv/meucloud'), findsOneWidget);
      expect(find.text('Criar o pool'), findsOneWidget);
      expect(find.text('zpool create x'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.text('Usar para o meu-cloud'), findsOneWidget);
      expect(find.text('Fechar'), findsOneWidget);
      // os discos voltam a poder escolher-se
      expect(
        tester.widget<CheckboxListTile>(tile('Disco B')).onChanged,
        isNotNull,
      );
    });

    testWidgets('o polling pára quando o trabalho acaba', (tester) async {
      job = jobJson();
      await pumpScreen(tester, settle: false);
      job = jobJson(state: 'done', mount: '/srv/meucloud');
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pumpAndSettle();
      final before = gets('/admin/disks/job');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(gets('/admin/disks/job'), before);
    });

    testWidgets('continua a tentar se um pedido de polling falhar', (
      tester,
    ) async {
      job = jobJson();
      await pumpScreen(tester, settle: false);
      final original = api.responder;
      api.responder = (r) async {
        if (r.path == '/admin/disks/job') throw _error('X', 'rede em baixo');
        return original(r);
      };
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('rede em baixo'), findsNothing);
      api.responder = original;
      job = jobJson(state: 'done', mount: '/srv/meucloud');
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pumpAndSettle();
      expect(find.text('"meucloud" criado em /srv/meucloud'), findsOneWidget);
    });

    testWidgets('com erro: mostra a falha, o log e não oferece "Usar"', (
      tester,
    ) async {
      job = jobJson(
        state: 'error',
        error: 'dispositivo ocupado',
        log: [
          logEntryJson(
            label: 'Apagar disco',
            command: 'wipefs -a /dev/sdb',
            ok: false,
          ),
        ],
      );
      await pumpScreen(tester);
      expect(find.text('Não foi possível criar "meucloud"'), findsOneWidget);
      expect(find.text('dispositivo ocupado'), findsOneWidget);
      expect(find.text('Apagar disco'), findsOneWidget);
      expect(find.byIcon(Icons.close), findsOneWidget);
      expect(find.text('Usar para o meu-cloud'), findsNothing);
      expect(find.text('Fechar'), findsOneWidget);
    });

    testWidgets('sem passos feitos o log fica vazio', (tester) async {
      job = jobJson(state: 'done', mount: '/srv/meucloud');
      await pumpScreen(tester);
      expect(find.byIcon(Icons.check), findsNothing);
    });

    testWidgets('"Fechar" chama dismiss e esconde o trabalho', (tester) async {
      job = jobJson(state: 'error', error: 'x');
      await pumpScreen(tester);
      await tester.tap(find.text('Fechar'));
      await tester.pumpAndSettle();
      expect(posted('/admin/disks/job/dismiss'), hasLength(1));
      expect(find.text('Fechar'), findsNothing);
      expect(find.textContaining('Não foi possível criar'), findsNothing);
    });

    testWidgets('erro ao fechar aparece no ecrã', (tester) async {
      job = jobJson(state: 'error', error: 'x');
      await pumpScreen(tester);
      final original = api.responder;
      api.responder = (r) async {
        if (r.path == '/admin/disks/job/dismiss') {
          throw _error('X', 'Não deu para fechar');
        }
        return original(r);
      };
      await tester.tap(find.text('Fechar'));
      await tester.pumpAndSettle();
      expect(find.text('Não deu para fechar'), findsOneWidget);
    });

    testWidgets(
      '"Usar para o meu-cloud" chama use e abre o ecrã de mudar de disco',
      (tester) async {
        job = jobJson(state: 'done', mount: '/srv/meucloud');
        await pumpScreen(tester);
        await tester.tap(find.text('Usar para o meu-cloud'));
        await tester.pumpAndSettle();
        expect(posted('/admin/disks/job/use'), hasLength(1));
        expect(find.byType(MigrationScreen), findsOneWidget);
        expect(find.text('Mudar de disco'), findsOneWidget);
      },
    );

    testWidgets('erro no use aparece e não abre o ecrã de mudar de disco', (
      tester,
    ) async {
      useError = _error('X', 'Já há uma mudança em curso');
      job = jobJson(state: 'done', mount: '/srv/meucloud');
      await pumpScreen(tester);
      await tester.tap(find.text('Usar para o meu-cloud'));
      await tester.pumpAndSettle();
      expect(find.text('Já há uma mudança em curso'), findsOneWidget);
      expect(find.byType(MigrationScreen), findsNothing);
    });

    testWidgets('mostra o aviso de como o meu-cloud passa para o conjunto', (
      tester,
    ) async {
      job = jobJson(state: 'done', mount: '/srv/meucloud');
      await pumpScreen(tester);
      expect(
        find.textContaining('o armazenamento atual fica intacto'),
        findsOneWidget,
      );
    });
  });

  group('troca de disco (PoolScreen)', () {
    late Map<String, dynamic> detail;
    ApiException? detailError;
    ApiException? replacePlanError;

    Map<String, dynamic> detailJson({
      String state = 'DEGRADED',
      Map<String, dynamic>? resilver,
    }) => {
      'name': 'tank',
      'state': state,
      'members': [
        {'id': 'sda', 'name': '/dev/sda', 'state': 'ONLINE', 'ok': true},
        {'id': 'sdb', 'name': '/dev/sdb', 'state': 'FAULTED', 'ok': false},
      ],
      'resilver': resilver,
    };

    setUp(() {
      detail = detailJson();
      detailError = null;
      replacePlanError = null;
      overview = overviewJson(
        disks: [
          diskJson('/dev/sda', model: 'Sistema', blocked: 'system'),
          diskJson('/dev/sdc', model: 'Disco Livre'),
          diskJson('/dev/sdd', model: 'Disco Usado', hasData: true),
          diskJson('/dev/sde', model: 'Disco Montado', blocked: 'mounted'),
        ],
      );
      plan = planJson(
        name: 'tank',
        disks: [diskJson('/dev/sdc', model: 'Disco Livre')],
        commands: ['zpool replace tank /dev/sdb /dev/sdc'],
      );
      final base = api.responder;
      api.responder = (r) async {
        switch ('${r.method} ${r.path}') {
          case 'GET /admin/disks/pools/tank':
            if (detailError != null) throw detailError!;
            return detail;
          case 'POST /admin/disks/pools/tank/replace-plan':
            if (replacePlanError != null) throw replacePlanError!;
            return plan;
        }
        return base(r);
      };
    });

    Future<void> pumpPool(
      WidgetTester tester, {
      Duration pollEvery = const Duration(seconds: 5),
    }) async {
      tester.view.physicalSize = const Size(800, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: PoolScreen(
            disks: DisksRepository(api),
            pool: 'tank',
            pollEvery: pollEvery,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    Finder replaceButton(String member) => find.descendant(
      of: find.widgetWithText(ListTile, member),
      matching: find.widgetWithText(TextButton, 'Trocar'),
    );

    Finder dialogButton(String label) => find.descendant(
      of: find.byType(AlertDialog),
      matching: find.ancestor(
        of: find.text(label),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
    );

    bool reviewEnabled(WidgetTester tester) =>
        tester.widget<FilledButton>(dialogButton('Rever o plano')).onPressed !=
        null;

    Future<void> openChooser(WidgetTester tester) async {
      await pumpPool(tester);
      await tester.tap(replaceButton('/dev/sdb'));
      await tester.pumpAndSettle();
    }

    Future<void> openPlan(WidgetTester tester) async {
      await openChooser(tester);
      await tester.tap(find.text('Disco Livre'));
      await tester.pumpAndSettle();
      await tester.tap(dialogButton('Rever o plano'));
      await tester.pumpAndSettle();
    }

    Future<void> fillConfirm(
      WidgetTester tester, {
      String name = 'tank',
      String password = 'segredo',
    }) async {
      await tester.enterText(
        find.widgetWithText(TextField, 'Nome do conjunto'),
        name,
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'A tua password'),
        password,
      );
      await tester.pump();
    }

    testWidgets('mostra um indicador enquanto carrega', (tester) async {
      final completer = Completer<Map<String, dynamic>>();
      api.responder = (_) => completer.future;
      await pumpPool(tester);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Conjunto "tank"'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('mostra o erro quando não consegue carregar', (tester) async {
      detailError = _error('X', 'Conjunto não encontrado');
      await pumpPool(tester);
      expect(find.text('Conjunto não encontrado'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('mostra o estado e os discos do conjunto', (tester) async {
      await pumpPool(tester);
      expect(find.text('Estado: DEGRADED'), findsOneWidget);
      expect(find.text('Discos do conjunto'), findsOneWidget);
      expect(find.text('/dev/sda'), findsOneWidget);
      expect(find.text('ONLINE'), findsOneWidget);
      expect(find.text('/dev/sdb'), findsOneWidget);
      expect(find.text('FAULTED'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('disco avariado tem o botão "Trocar" ativo e o aviso', (
      tester,
    ) async {
      await pumpPool(tester);
      expect(
        tester.widget<TextButton>(replaceButton('/dev/sdb')).onPressed,
        isNotNull,
      );
      expect(find.textContaining('Um disco falhou'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets(
      'durante a reconstrução mostra a percentagem e desativa "Trocar"',
      (tester) async {
        detail = detailJson(
          resilver: {'active': true, 'percent': 42, 'eta': '0h12m'},
        );
        await pumpPool(tester);
        expect(
          find.text('A reconstruir: 42.0% (faltam 0h12m)'),
          findsOneWidget,
        );
        expect(find.textContaining('Um disco falhou'), findsNothing);
        expect(
          tester.widget<TextButton>(replaceButton('/dev/sdb')).onPressed,
          isNull,
        );
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets('reconstrução sem tempo estimado mostra só a percentagem', (
      tester,
    ) async {
      detail = detailJson(
        resilver: {'active': true, 'percent': 7.5, 'eta': null},
      );
      await pumpPool(tester);
      expect(find.text('A reconstruir: 7.5%'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('o polling atualiza o ecrã e pára ao sair', (tester) async {
      await pumpPool(tester, pollEvery: const Duration(seconds: 1));
      int loads() => api.requests
          .where(
            (r) => r.method == 'GET' && r.path == '/admin/disks/pools/tank',
          )
          .length;
      expect(loads(), 1);
      expect(find.textContaining('A reconstruir'), findsNothing);

      detail = detailJson(
        resilver: {'active': true, 'percent': 10, 'eta': '1h'},
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(loads(), 2);
      expect(find.text('A reconstruir: 10.0% (faltam 1h)'), findsOneWidget);

      detail = detailJson(
        resilver: {'active': true, 'percent': 80, 'eta': '5m'},
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text('A reconstruir: 80.0% (faltam 5m)'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
      expect(loads(), 3);
    });

    testWidgets('um erro no polling mantém os dados e mostra o erro', (
      tester,
    ) async {
      await pumpPool(tester, pollEvery: const Duration(seconds: 1));
      detailError = _error('X', 'Servidor ocupado');
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text('Servidor ocupado'), findsOneWidget);
      expect(find.text('Estado: DEGRADED'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('o diálogo só lista discos livres', (tester) async {
      await openChooser(tester);
      expect(find.text('Trocar /dev/sdb'), findsOneWidget);
      expect(find.text('Disco Livre'), findsOneWidget);
      expect(find.text('Disco Usado'), findsOneWidget);
      expect(find.text('Sistema'), findsNothing);
      expect(find.text('Disco Montado'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('sem discos livres o diálogo avisa e não deixa continuar', (
      tester,
    ) async {
      overview = overviewJson(
        disks: [diskJson('/dev/sda', model: 'Sistema', blocked: 'system')],
      );
      await openChooser(tester);
      expect(
        find.text('Não há discos livres: liga um disco novo e atualiza.'),
        findsOneWidget,
      );
      expect(reviewEnabled(tester), isFalse);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('"Rever o plano" só fica ativo depois de escolher um disco', (
      tester,
    ) async {
      await openChooser(tester);
      expect(reviewEnabled(tester), isFalse);
      await tester.tap(find.text('Disco Livre'));
      await tester.pumpAndSettle();
      expect(reviewEnabled(tester), isTrue);
      expect(find.byType(CheckboxListTile), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('disco com dados exige confirmar que se apaga', (tester) async {
      await openChooser(tester);
      await tester.tap(find.text('Disco Usado'));
      await tester.pumpAndSettle();
      expect(find.byType(CheckboxListTile), findsOneWidget);
      expect(reviewEnabled(tester), isFalse);
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      expect(reviewEnabled(tester), isTrue);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('cancelar o diálogo não pede plano', (tester) async {
      await openChooser(tester);
      await tester.tap(find.text('Disco Livre'));
      await tester.pumpAndSettle();
      await tester.tap(dialogButton('Cancelar'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(posted('/admin/disks/pools/tank/replace-plan'), isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('rever o plano envia membro, disco e wipe', (tester) async {
      await openChooser(tester);
      await tester.tap(find.text('Disco Usado'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.tap(dialogButton('Rever o plano'));
      await tester.pumpAndSettle();
      final sent = posted('/admin/disks/pools/tank/replace-plan');
      expect(sent, hasLength(1));
      expect(sent.single.data, {
        'member': 'sdb',
        'newDiskId': '/dev/sdd',
        'wipe': true,
      });
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('erro ao pedir o plano aparece e não abre o plano', (
      tester,
    ) async {
      replacePlanError = _error('X', 'Disco pequeno demais');
      await openPlan(tester);
      expect(find.text('Disco pequeno demais'), findsOneWidget);
      expect(find.text('Comandos que vão correr'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('o plano da troca mostra os comandos e esconde o resumo', (
      tester,
    ) async {
      await openPlan(tester);
      expect(find.text('Comandos que vão correr'), findsOneWidget);
      expect(find.text('zpool replace tank /dev/sdb /dev/sdc'), findsOneWidget);
      expect(find.textContaining('Espaço útil'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('cancelar no plano não cria nada e volta ao conjunto', (
      tester,
    ) async {
      await openPlan(tester);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(find.text('Conjunto "tank"'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(posted('/admin/disks/create'), isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets(
      'confirmar com nome e password chama create e volta ao conjunto',
      (tester) async {
        await openPlan(tester);
        await tester.tap(find.text('Continuar (vai apagar)'));
        await tester.pumpAndSettle();
        expect(find.text('Apagar os discos?'), findsOneWidget);
        await fillConfirm(tester);
        await tester.tap(dialogButton('Apagar e criar'));
        await tester.pumpAndSettle();
        final sent = posted('/admin/disks/create');
        expect(sent, hasLength(1));
        expect(sent.single.data, {
          'planId': 'abcdef0123456789abcdef0123456789',
          'confirmName': 'tank',
          'password': 'segredo',
        });
        expect(find.text('Conjunto "tank"'), findsOneWidget);
        expect(find.text('Comandos que vão correr'), findsNothing);
        expect(
          find.text('Troca começada: a reconstrução aparece aqui.'),
          findsOneWidget,
        );
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets('com o nome errado ou sem password não deixa apagar', (
      tester,
    ) async {
      await openPlan(tester);
      await tester.tap(find.text('Continuar (vai apagar)'));
      await tester.pumpAndSettle();
      bool enabled() =>
          tester
              .widget<FilledButton>(dialogButton('Apagar e criar'))
              .onPressed !=
          null;
      await fillConfirm(tester, name: 'outro');
      expect(enabled(), isFalse);
      await fillConfirm(tester, password: '');
      expect(enabled(), isFalse);
      expect(posted('/admin/disks/create'), isEmpty);
      await fillConfirm(tester);
      expect(enabled(), isTrue);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('erro no create (password errada) aparece no conjunto', (
      tester,
    ) async {
      createError = _error('BAD_PASSWORD', 'Password errada');
      await openPlan(tester);
      await tester.tap(find.text('Continuar (vai apagar)'));
      await tester.pumpAndSettle();
      await fillConfirm(tester);
      await tester.tap(dialogButton('Apagar e criar'));
      await tester.pumpAndSettle();
      expect(find.text('Password errada'), findsOneWidget);
      expect(
        find.text('Troca começada: a reconstrução aparece aqui.'),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
    });
  });
}
