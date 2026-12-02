import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/files/file_entry.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/features/files/files_screen.dart';
import 'package:meu_cloud/features/links/links_repository.dart';
import 'package:meu_cloud/features/links/my_links_screen.dart';
import 'package:meu_cloud/features/links/public_share_screen.dart';
import 'package:meu_cloud/features/links/share_link_dialog.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/home_navigation.dart';

Map<String, dynamic> linkJson({
  int id = 1,
  String name = 'Férias',
  String type = 'folder',
  String? expiresAt = '2026-12-03T10:00:00.000Z',
  bool hasPassword = false,
}) => {
  'id': id,
  'token': '$id.abc',
  'space': 'personal',
  'path': 'docs/$name',
  'name': name,
  'type': type,
  'hasPassword': hasPassword,
  'createdAt': '2026-11-26T10:00:00.000Z',
  'expiresAt': expiresAt,
};

void main() {
  late FakeApiClient api;
  late LinksRepository links;
  String? copied;

  setUp(() {
    api = FakeApiClient(); // baseUrl http://fake
    links = LinksRepository(api);
    copied = null;
  });

  void mockClipboard(WidgetTester tester) => tester
      .binding
      .defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      });

  group('LinksRepository', () {
    test(
      'criar envia caminho, validade e password; o link é /s/<token>',
      () async {
        api.responder = (_) async => {'link': linkJson()};
        final link = await links.create(
          Space.personal,
          'docs/Férias',
          expiresInDays: 7,
          password: 'gato',
        );
        final r = api.requests.single;
        expect(r.method, 'POST');
        expect(r.path, '/links');
        expect(r.query, {'space': 'personal'});
        expect(r.data, {
          'path': 'docs/Férias',
          'expiresInDays': 7,
          'password': 'gato',
        });
        expect(links.urlOf(link), 'http://fake/s/1.abc');
        expect(link.isFolder, isTrue);
      },
    );

    test('sem password e sem fim: não envia password, validade null', () async {
      api.responder = (_) async => {'link': linkJson(expiresAt: null)};
      final link = await links.create(
        Space.shared,
        'a.txt',
        expiresInDays: null,
        password: '',
      );
      expect(api.requests.single.data, {
        'path': 'a.txt',
        'expiresInDays': null,
      });
      expect(link.expiresAt, isNull);
      expect(link.isExpired(DateTime(2100)), isFalse);
    });

    test('PublicLinkClient junta o acesso da password aos pedidos', () async {
      api.responder = (r) async => r.path.endsWith('/unlock')
          ? {'access': 'ACESSO'}
          : {'entries': <Object>[]};
      final client = PublicLinkClient(api, '1.abc');
      await client.unlock('gato');
      await client.list('sub');
      expect(api.requests.last.query, {'path': 'sub', 'access': 'ACESSO'});
      expect(
        client.downloadUrl('sub/a.jpg').toString(),
        'http://fake/api/v1/public/1.abc/download?path=sub%2Fa.jpg&access=ACESSO',
      );
    });
  });

  group('diálogo "Partilhar link"', () {
    Future<void> open(WidgetTester tester) async {
      mockClipboard(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => ShareLinkDialog.show(
                  context,
                  links: links,
                  space: Space.personal,
                  entry: FileEntry(
                    name: 'Férias',
                    path: 'docs/Férias',
                    isFolder: true,
                    modifiedAt: DateTime(2026),
                  ),
                ),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
    }

    testWidgets('7 dias por defeito; cria, mostra e copia o link', (
      tester,
    ) async {
      api.responder = (_) async => {'link': linkJson(hasPassword: true)};
      await open(tester);
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '7 dias'))
            .selected,
        isTrue,
      );
      await tester.tap(find.text('30 dias'));
      await tester.enterText(find.byType(TextField), 'gato');
      await tester.tap(find.text('Criar link'));
      await tester.pumpAndSettle();

      expect(api.requests.single.data, {
        'path': 'docs/Férias',
        'expiresInDays': 30,
        'password': 'gato',
      });
      expect(find.text('http://fake/s/1.abc'), findsOneWidget);
      expect(find.text('Protegido por password.'), findsOneWidget);

      await tester.tap(find.text('Copiar link'));
      await tester.pumpAndSettle();
      expect(copied, 'http://fake/s/1.abc');
      expect(find.text('Link copiado'), findsOneWidget);
    });

    testWidgets('erro do servidor aparece no diálogo', (tester) async {
      api.responder = (_) async => throw const ApiException(
        code: 'FILE_NOT_FOUND',
        message: 'Ficheiro ou pasta não encontrado',
        statusCode: 404,
      );
      await open(tester);
      await tester.tap(find.text('Criar link'));
      await tester.pumpAndSettle();
      expect(find.text('Ficheiro ou pasta não encontrado'), findsOneWidget);
    });
  });

  group('"Os meus links"', () {
    Future<void> pump(WidgetTester tester) async {
      mockClipboard(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: MyLinksScreen(
            links: links,
            now: () => DateTime.utc(2026, 11, 27),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('lista com validade e password; copiar e revogar', (
      tester,
    ) async {
      api.responder = (r) async => r.method == 'GET'
          ? {
              'links': [
                linkJson(hasPassword: true),
                linkJson(
                  id: 2,
                  name: 'velho.txt',
                  type: 'file',
                  expiresAt: '2026-11-20T00:00:00.000Z',
                ),
              ],
            }
          : {};
      await pump(tester);
      expect(
        find.text('Pessoal/docs/Férias · expira a 03/12/2026 · com password'),
        findsOneWidget,
      );
      expect(find.text('Pessoal/docs/velho.txt · expirado'), findsOneWidget);
      // Expirado: não há "Copiar".
      expect(find.byTooltip('Copiar link'), findsOneWidget);

      await tester.tap(find.byTooltip('Copiar link'));
      await tester.pumpAndSettle();
      expect(copied, 'http://fake/s/1.abc');

      await tester.tap(find.byTooltip('Revogar').first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Revogar'));
      await tester.pumpAndSettle();
      expect(
        api.requests.where((r) => r.method == 'DELETE').single.path,
        '/links/1',
      );
      expect(find.text('Link revogado'), findsOneWidget);
    });

    testWidgets('sem links: explica como criar', (tester) async {
      api.responder = (_) async => {'links': <Object>[]};
      await pump(tester);
      expect(find.textContaining('Ainda não criaste links'), findsOneWidget);
    });
  });

  group('página pública', () {
    late List<(Uri, String)> downloads;

    Future<void> pump(WidgetTester tester) async {
      downloads = [];
      await tester.pumpWidget(
        MaterialApp(
          home: PublicShareScreen(
            client: PublicLinkClient(api, '1.abc'),
            onDownload: (url, name) => downloads.add((url, name)),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('pasta: navega nas subpastas e descarrega ficheiros', (
      tester,
    ) async {
      api.responder = (r) async {
        if (r.path == '/public/1.abc') {
          return {'name': 'Férias', 'type': 'folder', 'needsPassword': false};
        }
        final sub = r.query?['path'] ?? '';
        return {
          'entries': [
            if (sub == '')
              {
                'name': '2024',
                'path': '2024',
                'type': 'folder',
                'modifiedAt': '2026-01-01T00:00:00Z',
              },
            {
              'name': 'nota.txt',
              'path': sub == '' ? 'nota.txt' : '$sub/nota.txt',
              'type': 'file',
              'size': 3,
              'modifiedAt': '2026-01-01T00:00:00Z',
            },
          ],
        };
      };
      await pump(tester);
      expect(find.text('Férias'), findsOneWidget);
      await tester.tap(find.text('2024'));
      await tester.pumpAndSettle();
      expect(find.text('Férias/2024'), findsOneWidget);
      await tester.tap(find.byTooltip('Descarregar'));
      expect(downloads.single.$2, 'nota.txt');
      expect(downloads.single.$1.queryParameters['path'], '2024/nota.txt');

      await tester.tap(find.byTooltip('Pasta acima'));
      await tester.pumpAndSettle();
      expect(find.text('2024'), findsOneWidget);
    });

    testWidgets('com password: pede-a, mostra o erro e depois abre', (
      tester,
    ) async {
      var unlocked = false;
      api.responder = (r) async {
        if (r.path.endsWith('/unlock')) {
          if ((r.data! as Map)['password'] != 'gato') {
            throw const ApiException(
              code: 'LINK_PASSWORD_WRONG',
              message: 'Password errada',
              statusCode: 401,
            );
          }
          unlocked = true;
          return {'access': 'A'};
        }
        return unlocked
            ? {
                'name': 'nota.txt',
                'type': 'file',
                'size': 3,
                'needsPassword': false,
              }
            : {'needsPassword': true};
      };
      await pump(tester);
      expect(
        find.text('Este link está protegido por password.'),
        findsOneWidget,
      );

      await tester.enterText(find.byType(TextField), 'cão');
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Password errada'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'gato');
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      expect(find.text('nota.txt'), findsWidgets);
      await tester.tap(find.text('Descarregar'));
      expect(downloads.single.$1.queryParameters['access'], 'A');
    });

    testWidgets('link inválido ou expirado: mensagem clara', (tester) async {
      api.responder = (_) async => throw const ApiException(
        code: 'LINK_NOT_FOUND',
        message: 'Link não encontrado, expirado ou revogado',
        statusCode: 404,
      );
      await pump(tester);
      expect(
        find.text('Link não encontrado, expirado ou revogado'),
        findsOneWidget,
      );
    });
  });

  group('no ecrã dos ficheiros', () {
    Future<void> pumpFiles(WidgetTester tester) async {
      mockClipboard(tester);
      api.responder = (r) async => r.path == '/files'
          ? {
              'entries': [
                {
                  'name': 'nota.txt',
                  'path': 'nota.txt',
                  'type': 'file',
                  'size': 3,
                  'modifiedAt': '2026-01-01T00:00:00Z',
                },
              ],
            }
          : {'link': linkJson(name: 'nota.txt', type: 'file')};
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: FilesScreen(
            files: FilesRepository(api),
            user: const User(id: 1, username: 'paulo', role: 'user'),
            onLogout: () {},
            links: links,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('"Partilhar link" no menu de um ficheiro cria o link', (
      tester,
    ) async {
      await pumpFiles(tester);
      await tester.tap(find.byTooltip('Mais ações').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Partilhar link'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Criar link'));
      await tester.pumpAndSettle();
      expect(api.requests.where((r) => r.path == '/links').single.data, {
        'path': 'nota.txt',
        'expiresInDays': 7,
      });
    });

    testWidgets('"Os meus links" em "Mais opções"', (tester) async {
      await pumpFiles(tester);
      await tapHomeTab(tester, 'Mais');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Os meus links'));
      await tester.pumpAndSettle();
      expect(find.byType(MyLinksScreen), findsOneWidget);
    });
  });
}
