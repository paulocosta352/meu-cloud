import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/disks/disks_repository.dart';
import 'package:meu_cloud/features/external/external_folders_screen.dart';
import 'package:meu_cloud/features/external/external_repository.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/features/files/files_screen.dart';
import 'package:meu_cloud/features/network/network_repository.dart';
import 'package:meu_cloud/features/network/network_screen.dart';
import 'package:meu_cloud/features/storage/server_settings_screen.dart';
import 'package:meu_cloud/features/storage/storage_repository.dart';
import 'package:meu_cloud/features/storage/storage_screen.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/storage_json.dart';
import '../../helpers/home_navigation.dart';

void main() {
  late FakeApiClient api;

  setUp(() => api = FakeApiClient());

  Future<void> pumpScreen(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(home: StorageScreen(storage: StorageRepository(api))),
  );

  testWidgets('mostra um indicador enquanto carrega', (tester) async {
    final completer = Completer<Map<String, dynamic>>();
    api.responder = (_) => completer.future;
    await pumpScreen(tester);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    completer.complete(storageJson());
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('utilizador normal: disco, cloud e o seu espaço', (tester) async {
    api.responder = (_) async => storageJson();
    await pumpScreen(tester);
    await tester.pumpAndSettle();

    expect(find.text('Disponível'), findsOneWidget);
    expect(find.text('Pasta no servidor'), findsNothing);
    expect(find.text('1000 MB'), findsOneWidget); // total do disco
    expect(find.text('600 MB'), findsOneWidget); // livre
    expect(find.text('250 MB'), findsOneWidget); // outros
    expect(find.text('42'), findsOneWidget); // ficheiros na cloud
    await tester.scrollUntilVisible(find.text('O meu espaço'), 100);
    expect(find.text('50,0 MB · 10 ficheiro(s)'), findsOneWidget);
    expect(find.text('Por utilizador'), findsNothing);
  });

  testWidgets('admin: vê a pasta e o uso por utilizador', (tester) async {
    api.responder = (_) async => storageJson(admin: true);
    await pumpScreen(tester);
    await tester.pumpAndSettle();

    expect(find.text('/mnt/cloud'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('ana'), 100);
    expect(find.text('Por utilizador'), findsOneWidget);
    expect(find.text('20,0 MB · sem limite'), findsOneWidget);
    expect(find.text('2 ficheiro(s)'), findsOneWidget);
  });

  testWidgets('erro da API aparece no ecrã', (tester) async {
    api.responder = (_) async => throw const ApiException(
      code: 'STORAGE_UNAVAILABLE',
      message: 'Armazenamento indisponível',
      statusCode: 503,
    );
    await pumpScreen(tester);
    await tester.pumpAndSettle();
    expect(find.text('Armazenamento indisponível'), findsOneWidget);
  });

  testWidgets('Atualizar volta a pedir o estado', (tester) async {
    api.responder = (_) async => storageJson();
    await pumpScreen(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Atualizar'));
    await tester.pumpAndSettle();
    expect(api.requests.where((r) => r.path == '/storage'), hasLength(2));
  });

  group('quotas', () {
    const gb = 1024 * 1024 * 1024;

    Future<void> pumpAdmin(WidgetTester tester) => tester.pumpWidget(
      MaterialApp(
        home: StorageScreen(storage: StorageRepository(api), isAdmin: true),
      ),
    );

    testWidgets('mostra "X de Y (Z%)" quando há quota', (tester) async {
      api.responder = (_) async => storageJson(
        cloudQuota: 300 * 1024 * 1024,
        myQuota: 100 * 1024 * 1024,
      );
      await pumpScreen(tester);
      await tester.pumpAndSettle();
      expect(find.text('150 MB de 300 MB (50%)'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('O meu espaço'), 100);
      expect(find.text('80,0 MB de 100 MB (80%)'), findsOneWidget);
    });

    testWidgets('sem quota mostra "sem limite"', (tester) async {
      api.responder = (_) async => storageJson();
      await pumpScreen(tester);
      await tester.pumpAndSettle();
      expect(find.text('150 MB · sem limite'), findsOneWidget);
    });

    testWidgets('utilizador normal não vê botões de editar', (tester) async {
      api.responder = (_) async => storageJson();
      await pumpScreen(tester);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.edit), findsNothing);
    });

    testWidgets('admin define a quota da cloud em GB (aceita vírgula)', (
      tester,
    ) async {
      api.responder = (_) async => storageJson(admin: true);
      await pumpAdmin(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Alterar quota da cloud'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '1,5');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();

      final put = api.requests.singleWhere((r) => r.method == 'PUT');
      expect(put.path, '/admin/storage/quota');
      expect(put.data, {'quotaBytes': (1.5 * gb).round()});
      // Volta a carregar o estado depois de guardar.
      expect(api.requests.where((r) => r.path == '/storage'), hasLength(2));
    });

    testWidgets('admin remove a quota de um utilizador ("Sem limite")', (
      tester,
    ) async {
      api.responder = (_) async => storageJson(admin: true, anaQuota: 2 * gb);
      await pumpAdmin(tester);
      await tester.pumpAndSettle();
      // Vai até ao fim da lista (o botão da ana é o último).
      await tester.scrollUntilVisible(
        find.textContaining('Atualizado às'),
        200,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Alterar quota de ana'));
      await tester.pumpAndSettle();
      // O campo vem preenchido com a quota atual.
      expect(find.text('Quota de ana'), findsOneWidget);
      expect(find.widgetWithText(TextField, '2'), findsOneWidget);
      await tester.tap(find.text('Sem limite'));
      await tester.pumpAndSettle();

      final put = api.requests.singleWhere((r) => r.method == 'PUT');
      expect(put.path, '/users/2/quota');
      expect(put.data, {'quotaBytes': null});
    });

    testWidgets('valor inválido mostra erro e não guarda', (tester) async {
      api.responder = (_) async => storageJson(admin: true);
      await pumpAdmin(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Alterar quota da cloud'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '0');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(find.text('Indica um valor em GB maior que 0'), findsOneWidget);
      expect(api.requests.where((r) => r.method == 'PUT'), isEmpty);
    });

    testWidgets('Cancelar não guarda nada', (tester) async {
      api.responder = (_) async => storageJson(admin: true);
      await pumpAdmin(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Alterar quota da cloud'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(api.requests.where((r) => r.method == 'PUT'), isEmpty);
    });

    testWidgets('Atualizar pede ao servidor para recalcular', (tester) async {
      api.responder = (_) async => storageJson();
      await pumpScreen(tester);
      await tester.pumpAndSettle();
      expect(api.requests.first.query, isEmpty);
      await tester.tap(find.byTooltip('Atualizar'));
      await tester.pumpAndSettle();
      expect(api.requests.last.query, {'refresh': 'true'});
    });
  });

  group('botão no ecrã de ficheiros', () {
    const user = User(id: 1, username: 'paulo', role: 'user');

    Widget files({StorageRepository? storage}) => MaterialApp(
      home: FilesScreen(
        files: FilesRepository(api),
        user: user,
        onLogout: () {},
        storage: storage,
      ),
    );

    testWidgets('sem StorageRepository não aparece', (tester) async {
      api.responder = (_) async => {'entries': <dynamic>[]};
      await tester.pumpWidget(files());
      await tester.pumpAndSettle();
      await tapHomeTab(tester, 'Mais');
      expect(moreItem('Armazenamento'), findsNothing);
    });

    testWidgets('abre o ecrã de armazenamento', (tester) async {
      api.responder = (r) async =>
          r.path == '/storage' ? storageJson() : {'entries': <dynamic>[]};
      await tester.pumpWidget(files(storage: StorageRepository(api)));
      await tester.pumpAndSettle();
      await openFromMore(tester, 'Armazenamento');
      await tester.pumpAndSettle();
      expect(find.text('Disco do servidor'), findsOneWidget);
    });
  });

  group('botão "Pastas dos discos"', () {
    Future<void> pumpWith(
      WidgetTester tester, {
      required bool isAdmin,
      bool withExternal = true,
    }) async {
      api.responder = (r) async => r.path == '/admin/external'
          ? {'folders': <dynamic>[]}
          : storageJson(admin: isAdmin);
      await tester.pumpWidget(
        MaterialApp(
          home: StorageScreen(
            storage: StorageRepository(api),
            isAdmin: isAdmin,
            external: withExternal ? ExternalRepository(api) : null,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('admin com external: aparece e abre o ecrã das pastas', (
      tester,
    ) async {
      await pumpWith(tester, isAdmin: true);
      expect(find.byTooltip('Pastas dos discos'), findsOneWidget);
      await tester.tap(find.byTooltip('Pastas dos discos'));
      await tester.pumpAndSettle();
      expect(find.byType(ExternalFoldersScreen), findsOneWidget);
      expect(api.requests.last.path, '/admin/external');
    });

    testWidgets('utilizador normal: não aparece, mesmo com external', (
      tester,
    ) async {
      await pumpWith(tester, isAdmin: false);
      expect(find.byTooltip('Pastas dos discos'), findsNothing);
    });

    testWidgets('admin sem external: não aparece', (tester) async {
      await pumpWith(tester, isAdmin: true, withExternal: false);
      expect(find.byTooltip('Pastas dos discos'), findsNothing);
    });
  });

  group('botão "Rede"', () {
    Future<void> pumpWith(
      WidgetTester tester, {
      required bool isAdmin,
      bool withNetwork = true,
    }) async {
      api.responder = (r) async => r.path == '/network/traffic'
          ? {'available': false, 'samples': <dynamic>[]}
          : storageJson(admin: isAdmin);
      await tester.pumpWidget(
        MaterialApp(
          home: StorageScreen(
            storage: StorageRepository(api),
            isAdmin: isAdmin,
            network: withNetwork ? NetworkRepository(api) : null,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('admin com network: aparece e abre o ecrã da rede', (
      tester,
    ) async {
      await pumpWith(tester, isAdmin: true);
      expect(find.byTooltip('Rede'), findsOneWidget);
      await tester.tap(find.byTooltip('Rede'));
      await tester.pump();
      await tester.pump();
      expect(find.byType(NetworkScreen), findsOneWidget);
      expect(api.requests.last.path, '/network/traffic');
      // Sai do ecrã para parar o relógio que atualiza o tráfego.
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('utilizador normal: não aparece, mesmo com network', (
      tester,
    ) async {
      await pumpWith(tester, isAdmin: false);
      expect(find.byTooltip('Rede'), findsNothing);
    });

    testWidgets('admin sem network: não aparece', (tester) async {
      await pumpWith(tester, isAdmin: true, withNetwork: false);
      expect(find.byTooltip('Rede'), findsNothing);
    });
  });

  group('botão "Definições do servidor"', () {
    Future<void> pumpWith(
      WidgetTester tester, {
      required bool isAdmin,
      bool withDisks = false,
    }) async {
      api.responder = (_) async => storageJson(admin: isAdmin);
      await tester.pumpWidget(
        MaterialApp(
          home: StorageScreen(
            storage: StorageRepository(api),
            isAdmin: isAdmin,
            disks: withDisks ? DisksRepository(api) : null,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('admin: o botão aparece', (tester) async {
      await pumpWith(tester, isAdmin: true);
      expect(find.text('Definições do servidor'), findsOneWidget);
    });

    testWidgets('utilizador normal: o botão não aparece', (tester) async {
      await pumpWith(tester, isAdmin: false);
      expect(find.text('Definições do servidor'), findsNothing);
    });

    testWidgets('admin: abre as definições e passa os repositórios', (
      tester,
    ) async {
      await pumpWith(tester, isAdmin: true, withDisks: true);
      await tester.tap(find.text('Definições do servidor'));
      await tester.pumpAndSettle();
      expect(find.byType(ServerSettingsScreen), findsOneWidget);
      expect(find.text('Discos e redundância'), findsOneWidget);
      expect(find.text('Mudar de disco'), findsOneWidget);
      // Não foram dados: não há atalhos para eles.
      expect(find.text('Saúde dos discos'), findsNothing);
      expect(find.text('Rede'), findsNothing);
    });

    testWidgets('voltar das definições regressa ao armazenamento', (
      tester,
    ) async {
      await pumpWith(tester, isAdmin: true);
      await tester.tap(find.text('Definições do servidor'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(ServerSettingsScreen), findsNothing);
      expect(find.byType(StorageScreen), findsOneWidget);
    });
  });

  group('engrenagem das definições no ecrã de ficheiros', () {
    Widget files({
      required String role,
      StorageRepository? storage,
      DisksRepository? disks,
    }) => MaterialApp(
      home: FilesScreen(
        files: FilesRepository(api),
        user: User(id: 1, username: 'paulo', role: role),
        onLogout: () {},
        storage: storage,
        disks: disks,
      ),
    );

    setUp(() => api.responder = (_) async => {'entries': <dynamic>[]});

    testWidgets('admin com armazenamento: aparece e abre as definições', (
      tester,
    ) async {
      await tester.pumpWidget(
        files(
          role: 'admin',
          storage: StorageRepository(api),
          disks: DisksRepository(api),
        ),
      );
      await tester.pumpAndSettle();
      await openFromMore(tester, 'Definições do servidor');
      await tester.pumpAndSettle();
      expect(find.byType(ServerSettingsScreen), findsOneWidget);
      expect(find.text('Discos e redundância'), findsOneWidget);
      expect(find.text('Mudar de disco'), findsOneWidget);
      expect(find.text('Saúde dos discos'), findsNothing);
    });

    testWidgets('utilizador normal: não aparece', (tester) async {
      await tester.pumpWidget(
        files(role: 'user', storage: StorageRepository(api)),
      );
      await tester.pumpAndSettle();
      await tapHomeTab(tester, 'Mais');
      expect(moreItem('Definições do servidor'), findsNothing);
    });

    testWidgets('admin sem armazenamento: não aparece', (tester) async {
      await tester.pumpWidget(files(role: 'admin'));
      await tester.pumpAndSettle();
      await tapHomeTab(tester, 'Mais');
      expect(moreItem('Definições do servidor'), findsNothing);
    });
  });
}
