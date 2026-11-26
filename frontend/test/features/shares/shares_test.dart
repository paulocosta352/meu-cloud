import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/auth/auth_repository.dart';
import 'package:meu_cloud/features/files/file_entry.dart';
import 'package:meu_cloud/features/files/files_repository.dart';
import 'package:meu_cloud/features/files/files_screen.dart';
import 'package:meu_cloud/features/files/resumable_uploader.dart';
import 'package:meu_cloud/features/shares/share_people_dialog.dart';
import 'package:meu_cloud/features/shares/shares_repository.dart';

import '../../helpers/fake_api_client.dart';

Map<String, dynamic> shareJson({
  int id = 7,
  bool canEdit = false,
  String user = 'rui',
  String? path = 'Família',
}) => {
  'id': id,
  'name': 'Família',
  'path': ?path,
  'owner': 'ana',
  'user': user,
  'canEdit': canEdit,
  'createdAt': '2026-11-26T10:00:00.000Z',
};

Map<String, dynamic> fileJson(
  String name, {
  String? path,
  bool folder = false,
}) => {
  'name': name,
  'path': path ?? name,
  'type': folder ? 'folder' : 'file',
  if (!folder) 'size': 3,
  'modifiedAt': '2026-01-01T00:00:00Z',
};

void main() {
  late FakeApiClient api;
  late SharesRepository shares;

  setUp(() {
    api = FakeApiClient();
    shares = SharesRepository(api);
  });

  group('SharesRepository e FilesRepository.forShare', () {
    test('partilhar, listar, mudar permissão e retirar', () async {
      api.responder = (r) async => switch (r.method) {
        'POST' => {'share': shareJson(canEdit: true)},
        'GET' => {
          'shares': [shareJson(path: null)],
        },
        _ => {},
      };
      final s = await shares.share('Família', 'rui', canEdit: true);
      expect(api.requests.last.data, {
        'path': 'Família',
        'username': 'rui',
        'canEdit': true,
      });
      expect(s.canEdit, isTrue);

      final incoming = await shares.incoming();
      expect(api.requests.last.path, '/shares/incoming');
      expect(incoming.single.path, isNull);
      await shares.outgoing();
      expect(api.requests.last.path, '/shares');

      await shares.setCanEdit(7, false);
      expect(api.requests.last.method, 'PUT');
      expect(api.requests.last.data, {'canEdit': false});
      await shares.remove(7);
      expect(api.requests.last.method, 'DELETE');
      expect(api.requests.last.path, '/shares/7');
    });

    test('dentro de uma partilha, todos os pedidos levam ?share=', () async {
      api.responder = (r) async => {'entries': <Object>[]};
      final files = FilesRepository(api).forShare(7);
      await files.list(Space.personal, 'sub');
      expect(api.requests.last.query, {
        'space': 'personal',
        'share': '7',
        'path': 'sub',
      });
      await files.createFolder(space: Space.personal, path: '', name: 'Nova');
      expect(api.requests.last.query, {'space': 'personal', 'share': '7'});
      // Fora de uma partilha, nada muda.
      await FilesRepository(api).list(Space.personal, '');
      expect(api.requests.last.query, {'space': 'personal', 'path': ''});
    });

    test('envio retomável numa partilha também leva ?share=', () async {
      api.responder = (r) async => r.method == 'POST'
          ? {'id': 'u1', 'offset': 0, 'chunkSize': 10}
          : {'offset': 1, 'done': true};
      await FilesRepository(api)
          .forShare(7)
          .uploadItems(
            space: Space.personal,
            path: '',
            items: [
              UploadItem(
                name: 'a.txt',
                size: 1,
                openRead: (s, e) => Stream.value([65]),
              ),
            ],
          );
      expect(api.requests.first.query, {'space': 'personal', 'share': '7'});
    });
  });

  group('diálogo "Partilhar com pessoas"', () {
    testWidgets('mostra quem tem acesso; partilha, muda e retira acesso', (
      tester,
    ) async {
      var current = [shareJson(user: 'eva')];
      api.responder = (r) async {
        if (r.method == 'POST') {
          current = [...current, shareJson(id: 8, canEdit: true)];
          return {'share': current.last};
        }
        if (r.method == 'GET') {
          return {
            'shares': [
              ...current,
              shareJson(id: 99, user: 'zé', path: 'Outra pasta'),
            ],
          };
        }
        return {};
      };
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SharePeopleDialog(
              shares: shares,
              folder: FileEntry(
                name: 'Família',
                path: 'Família',
                isFolder: true,
                modifiedAt: DateTime(2026),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Só as partilhas DESTA pasta.
      expect(find.text('eva'), findsOneWidget);
      expect(find.text('zé'), findsNothing);
      expect(find.text('Só ver'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'rui');
      await tester.tap(find.text('Pode editar').first);
      await tester.tap(find.widgetWithText(FilledButton, 'Partilhar'));
      await tester.pumpAndSettle();
      expect(api.requests.firstWhere((r) => r.method == 'POST').data, {
        'path': 'Família',
        'username': 'rui',
        'canEdit': true,
      });
      expect(find.text('rui'), findsOneWidget);

      await tester.tap(find.byTooltip('Retirar acesso a eva'));
      await tester.pumpAndSettle();
      expect(
        api.requests.where((r) => r.method == 'DELETE').single.path,
        '/shares/7',
      );
    });

    testWidgets('erro (ex.: pessoa inexistente) aparece no diálogo', (
      tester,
    ) async {
      api.responder = (r) async {
        if (r.method == 'POST') {
          throw const ApiException(
            code: 'USER_NOT_FOUND',
            message: 'Utilizador não encontrado',
            statusCode: 404,
          );
        }
        return {'shares': <Object>[]};
      };
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SharePeopleDialog(
              shares: shares,
              folder: FileEntry(
                name: 'F',
                path: 'F',
                isFolder: true,
                modifiedAt: DateTime(2026),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Ainda ninguém.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'ninguém');
      await tester.tap(find.widgetWithText(FilledButton, 'Partilhar'));
      await tester.pumpAndSettle();
      expect(find.text('Utilizador não encontrado'), findsOneWidget);
    });
  });

  group('separador "Comigo" no ecrã dos ficheiros', () {
    Future<void> pump(WidgetTester tester, {bool canEdit = false}) async {
      api.responder = (r) async {
        if (r.path == '/shares/incoming') {
          return {
            'shares': [shareJson(canEdit: canEdit, path: null)],
          };
        }
        if (r.path == '/files') {
          final inShare = r.query?['share'] == '7';
          return {
            'entries': inShare
                ? [fileJson('foto.jpg')]
                : [fileJson('docs', folder: true)],
          };
        }
        return {};
      };
      await tester.pumpWidget(
        MaterialApp(
          home: FilesScreen(
            files: FilesRepository(api),
            user: const User(id: 2, username: 'rui', role: 'user'),
            onLogout: () {},
            shares: shares,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Comigo'));
      await tester.pumpAndSettle();
    }

    testWidgets('lista as pastas partilhadas e abre uma (só ver)', (
      tester,
    ) async {
      await pump(tester);
      expect(find.text('De ana · só ver'), findsOneWidget);
      // Na lista de partilhas não se envia nada.
      expect(find.text('Enviar'), findsNothing);

      await tester.tap(find.text('Família'));
      await tester.pumpAndSettle();
      expect(find.text('foto.jpg'), findsOneWidget);
      expect(api.requests.last.query?['share'], '7');
      expect(find.text('Enviar'), findsNothing); // só ver
      final newFolder = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.create_new_folder),
      );
      expect(newFolder.onPressed, isNull);

      // Voltar à lista de partilhas.
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(find.text('De ana · só ver'), findsOneWidget);
    });

    testWidgets('pasta onde posso editar: pode enviar', (tester) async {
      await pump(tester, canEdit: true);
      await tester.tap(find.text('Família'));
      await tester.pumpAndSettle();
      expect(find.text('Enviar'), findsOneWidget);
    });

    testWidgets('sair de uma pasta partilhada', (tester) async {
      await pump(tester);
      await tester.tap(find.byTooltip('Sair da pasta'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Sair'));
      await tester.pumpAndSettle();
      expect(
        api.requests.where((r) => r.method == 'DELETE').single.path,
        '/shares/7',
      );
    });

    testWidgets('sem nada partilhado: explica', (tester) async {
      await pump(tester);
      api.responder = (r) async => {
        'shares': <Object>[],
        'entries': <Object>[],
      };
      await tester.tap(find.text('Pessoal'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Comigo'));
      await tester.pumpAndSettle();
      expect(
        find.text('Ainda ninguém partilhou pastas contigo.'),
        findsOneWidget,
      );
    });

    testWidgets('"Partilhar com pessoas" só nas pastas do espaço pessoal', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.text('Pessoal'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Mais ações').first);
      await tester.pumpAndSettle();
      expect(find.text('Partilhar com pessoas'), findsOneWidget);
    });
  });
}
