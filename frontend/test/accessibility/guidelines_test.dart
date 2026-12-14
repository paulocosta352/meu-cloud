import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/auth/account_screen.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/auth/login_screen.dart';
import 'package:meu_cloud/features/auth/register_screen.dart';
import 'package:meu_cloud/features/disks/disks_repository.dart';
import 'package:meu_cloud/features/files/file_sort.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/features/files/files_screen.dart';
import 'package:meu_cloud/features/legal/legal.dart';
import 'package:meu_cloud/features/files/file_entry.dart';
import 'package:meu_cloud/features/links/public_share_screen.dart';
import 'package:meu_cloud/features/links/links_repository.dart';
import 'package:meu_cloud/features/photos/photos_screen.dart';
import 'package:meu_cloud/features/setup/setup_repository.dart';
import 'package:meu_cloud/features/setup/setup_screen.dart';
import 'package:meu_cloud/features/storage/server_settings_screen.dart';
import 'package:meu_cloud/features/storage/storage_repository.dart';
import 'package:meu_cloud/features/updates/updates_repository.dart';
import 'package:meu_cloud/features/updates/updates_screen.dart';
import 'package:meu_cloud/features/vault/vault_crypto.dart';
import 'package:meu_cloud/features/vault/vault_repository.dart';
import 'package:meu_cloud/features/vault/vault_screen.dart';
import 'package:meu_cloud/theme/app_theme.dart';

import '../helpers/fake_api_client.dart';
import '../helpers/fake_token_storage.dart';
import '../helpers/fake_vault_server.dart';
import '../helpers/photos_json.dart';
import '../helpers/updates_json.dart';

/// Auditoria de acessibilidade (WCAG 2.1 AA / European Accessibility Act):
/// alvos de toque, etiquetas e contraste em cada ecrã principal, nos dois temas.
///
/// Os casos marcados com `skip: 'a11y: ...'` são falhas reais já identificadas;
/// ao corrigir o código, tira-se o skip.

enum _Theme { light, dark }

/// Monta o ecrã no tema pedido e deixa-o pronto a auditar.
typedef _Pump = Future<void> Function(
  WidgetTester tester,
  Widget Function(Widget) app,
);

Widget Function(Widget) _appFor(_Theme t) =>
    (home) => MaterialApp(
      theme: t == _Theme.light ? buildLightTheme() : buildDarkTheme(),
      home: home,
    );

Future<void> _audit(WidgetTester tester) async {
  final handle = tester.ensureSemantics();
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
  handle.dispose();
}

void _bigView(WidgetTester tester, [Size size = const Size(900, 2400)]) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Map<String, dynamic> _folder(String path) => {
  'name': path.split('/').last,
  'path': path,
  'type': 'folder',
  'modifiedAt': '2026-01-01T00:00:00Z',
};

Map<String, dynamic> _file(String path, int size, [String? mime]) => {
  'name': path.split('/').last,
  'path': path,
  'type': 'file',
  'size': size,
  'mimeType': mime,
  'modifiedAt': '2026-01-01T00:00:00Z',
};

void main() {
  /// Regista um teste por tema. [skipLight]/[skipDark] marcam falhas conhecidas.
  void screen(String name, _Pump pump, {String? skipLight, String? skipDark}) {
    for (final t in _Theme.values) {
      final skip = t == _Theme.light ? skipLight : skipDark;
      testWidgets(
        '$name (${t == _Theme.light ? 'tema claro' : 'tema escuro'}) cumpre as diretrizes'
        '${skip == null ? '' : ' [skip: $skip]'}',
        (tester) async {
          await pump(tester, _appFor(t));
          await _audit(tester);
        },
        skip: skip != null,
      );
    }
  }

  screen('login', (tester, app) async {
    final auth = AuthRepository(FakeApiClient(), FakeTokenStorage());
    await tester.pumpWidget(app(LoginScreen(auth: auth, onLoggedIn: (_) {})));
    await tester.pumpAndSettle();
  });

  screen('registo', (tester, app) async {
    _bigView(tester);
    final auth = AuthRepository(FakeApiClient(), FakeTokenStorage());
    await tester.pumpWidget(app(RegisterScreen(auth: auth)));
    await tester.pumpAndSettle();
  });

  screen('assistente de setup (passo 1)', (tester, app) async {
    _bigView(tester);
    final api = FakeApiClient();
    await tester.pumpWidget(
      app(
        SetupScreen(
          setup: SetupRepository(api),
          auth: AuthRepository(api, FakeTokenStorage()),
          status: const SetupStatus(needsStorage: true, needsAdmin: true),
          onDone: (_) {},
          waitForServer: Duration.zero,
        ),
      ),
    );
    await tester.pumpAndSettle();
  });

  for (final mode in [ViewMode.details, ViewMode.mediumIcons]) {
    screen(
      'lista de ficheiros (${mode == ViewMode.details ? 'detalhes' : 'grelha'})',
      (tester, app) async {
        _bigView(tester, const Size(1000, 900));
        final api = FakeApiClient()
          ..responder = (r) async => {
            'entries': [
              _folder('docs'),
              _folder('fotos'),
              _file('nota.txt', 120, 'text/plain'),
              _file('relatorio.pdf', 1536000, 'application/pdf'),
            ],
          };
        await tester.pumpWidget(
          app(
            FilesScreen(
              files: FilesRepository(api),
              user: const User(id: 1, username: 'paulo', role: 'user'),
              onLogout: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (mode != ViewMode.details) {
          await tester.tap(find.byType(PopupMenuButton<ViewMode>));
          await tester.pumpAndSettle();
          await tester.tap(find.text(mode.label).last, warnIfMissed: false);
          await tester.pumpAndSettle();
          expect(find.byType(GridView), findsOneWidget);
        }
      },
    );
  }

  screen('A minha conta', (tester, app) async {
    _bigView(tester);
    await tester.pumpWidget(
      app(
        AccountScreen(
          user: const User(id: 2, username: 'ana', role: 'user'),
          onDeleteAccount: (_) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
  });

  screen('Fotos (cronologia)', (tester, app) async {
    _bigView(tester, const Size(1000, 900));
    final api = FakeApiClient()
      ..responder = (r) async {
        switch (r.path) {
          case '/photos/scan':
          case '/photos/status':
            return photosStatusJson('done');
          case '/photos':
            return {
              'items': [
                photoJson('a.jpg', takenAt: '2020-03-15T12:00:00.000Z'),
                photoJson('b.jpg', takenAt: '2019-07-20T12:00:00.000Z'),
              ],
              'total': 2,
            };
          case '/photos/places':
            return {'places': <dynamic>[]};
        }
        return {};
      };
    await tester.pumpWidget(
      app(
        PhotosScreen(
          files: FilesRepository(api),
          space: Space.personal,
          pollEvery: const Duration(milliseconds: 50),
          showMapTiles: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
  });

  screen('Cofre (bloqueado)', (tester, app) async {
    _bigView(tester, const Size(900, 900));
    final api = FakeApiClient();
    FakeVaultServer(api);
    final crypto = VaultCrypto(iterations: 10, chunkSize: 16);
    await tester.runAsync(() async {
      await VaultRepository(api, crypto: crypto).create('password-do-cofre');
    });
    await tester.pumpWidget(
      app(
        VaultScreen(
          vault: VaultRepository(api, crypto: crypto),
          pickFiles: () async => [],
          saveFile: (name, bytes) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
  });

  screen('Definições do servidor', (tester, app) async {
    _bigView(tester);
    final api = FakeApiClient()
      ..responder = (_) async => throw const ApiException(
        code: 'X',
        message: 'Sem dados',
        statusCode: 500,
      );
    await tester.pumpWidget(
      app(
        ServerSettingsScreen(
          storage: StorageRepository(api),
          disks: DisksRepository(api),
        ),
      ),
    );
    await tester.pumpAndSettle();
  });

  screen('Atualizações', (tester, app) async {
    _bigView(tester, const Size(800, 2400));
    final api = FakeApiClient()..responder = (_) async => updatesJson();
    await tester.pumpWidget(
      app(UpdatesScreen(updates: UpdatesRepository(api))),
    );
    await tester.pumpAndSettle();
  });

  screen('termos (LegalGateScreen)', (tester, app) async {
    _bigView(tester, const Size(900, 900));
    await tester.pumpWidget(
      app(
        LegalGateScreen(
          load: (_, _) async => '# Termos do servidor\n\nUm parágrafo.',
          onAccept: () async {},
          onLogout: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
  });

  screen('partilha pública (pasta)', (tester, app) async {
    _bigView(tester, const Size(900, 900));
    final api = FakeApiClient()
      ..responder = (r) async {
        if (r.path == '/public/1.abc') {
          return {'name': 'Férias', 'type': 'folder', 'needsPassword': false};
        }
        return {
          'entries': [_folder('2024'), _file('nota.txt', 3)],
        };
      };
    await tester.pumpWidget(
      app(
        PublicShareScreen(
          client: PublicLinkClient(api, '1.abc'),
          onDownload: (url, name) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
  });
}
