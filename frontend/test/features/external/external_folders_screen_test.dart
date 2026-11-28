import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/external/external_folders_screen.dart';
import 'package:meu_cloud/features/external/external_repository.dart';

import '../../helpers/fake_api_client.dart';

Map<String, dynamic> folderJson({
  int id = 4,
  String name = 'Fotos',
  String path = '/mnt/d/Fotos',
  String everyone = 'none',
  bool available = true,
  List<Map<String, dynamic>> access = const [],
}) => {
  'id': id,
  'name': name,
  'path': path,
  'everyone': everyone,
  'available': available,
  'access': access,
};

Map<String, dynamic> diskJson(String mount) => {
  'mount': mount,
  'suggestedPath': '${mount}MeuCloud',
  'totalBytes': 1000 * 1024 * 1024,
  'freeBytes': 400 * 1024 * 1024,
  'isSystem': false,
  'isNetwork': false,
  'recommended': false,
};

const _error = ApiException(
  code: 'ALREADY_EXISTS',
  message: 'Essa pasta já foi juntada',
  statusCode: 409,
);

void main() {
  late FakeApiClient api;
  late ExternalRepository repo;

  setUp(() {
    api = FakeApiClient();
    repo = ExternalRepository(api);
  });

  Iterable<RecordedRequest> sent(String method) =>
      api.requests.where((r) => r.method == method);

  group('lista de pastas', () {
    Future<void> pumpList(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(home: ExternalFoldersScreen(repository: repo)),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('mostra um indicador enquanto carrega', (tester) async {
      final completer = Completer<Map<String, dynamic>>();
      api.responder = (_) => completer.future;
      await tester.pumpWidget(
        MaterialApp(home: ExternalFoldersScreen(repository: repo)),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      completer.complete({'folders': <dynamic>[]});
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('sem pastas: explica e diz que ainda não há nenhuma', (
      tester,
    ) async {
      api.responder = (_) async => {'folders': <dynamic>[]};
      await pumpList(tester);
      expect(find.text('Pastas dos discos'), findsOneWidget);
      expect(find.text('Ainda não juntaste nenhuma pasta.'), findsOneWidget);
      expect(find.textContaining('Ficam onde estão'), findsOneWidget);
      expect(find.text('Juntar pasta'), findsOneWidget);
    });

    testWidgets('com pastas: nome, caminho e quem as vê', (tester) async {
      api.responder = (_) async => {
        'folders': [
          folderJson(),
          folderJson(
            id: 5,
            name: 'Música',
            path: '/mnt/d/Música',
            everyone: 'view',
          ),
          folderJson(
            id: 6,
            name: 'Vídeos',
            path: '/mnt/d/Vídeos',
            everyone: 'edit',
          ),
          folderJson(
            id: 7,
            name: 'Docs',
            path: '/mnt/d/Docs',
            access: [
              {'userId': 2, 'username': 'ana', 'canEdit': true},
              {'userId': 3, 'username': 'rui', 'canEdit': false},
            ],
          ),
        ],
      };
      await pumpList(tester);
      expect(find.text('Ainda não juntaste nenhuma pasta.'), findsNothing);
      expect(find.text('Fotos'), findsOneWidget);
      expect(
        find.text('/mnt/d/Fotos\nAinda ninguém tem acesso'),
        findsOneWidget,
      );
      expect(find.text('/mnt/d/Música\nTodos podem ver'), findsOneWidget);
      expect(find.text('/mnt/d/Vídeos\nTodos podem editar'), findsOneWidget);
      expect(find.text('/mnt/d/Docs\n2 pessoa(s) com acesso'), findsOneWidget);
    });

    testWidgets('disco desligado: avisa que não está ligado', (tester) async {
      api.responder = (_) async => {
        'folders': [folderJson(available: false)],
      };
      await pumpList(tester);
      expect(
        find.text('/mnt/d/Fotos\nO disco desta pasta não está ligado.'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.portable_wifi_off), findsOneWidget);
    });

    testWidgets('erro ao carregar mostra a mensagem do servidor', (
      tester,
    ) async {
      api.responder = (_) async => throw const ApiException(
        code: 'FORBIDDEN',
        message: 'Sem permissão',
        statusCode: 403,
      );
      await pumpList(tester);
      expect(find.text('Sem permissão'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('tocar numa pasta abre o ecrã dessa pasta', (tester) async {
      api.responder = (r) async => r.path == '/users'
          ? {'users': <dynamic>[]}
          : {
              'folders': [folderJson()],
            };
      await pumpList(tester);
      await tester.tap(find.text('Fotos'));
      await tester.pumpAndSettle();
      expect(find.byType(ExternalFolderScreen), findsOneWidget);
      expect(find.text('/mnt/d/Fotos'), findsOneWidget);
    });
  });

  group('juntar uma pasta', () {
    /// Servidor falso: discos -> subpastas, e o POST cria a pasta.
    void server({bool failCreate = false}) {
      api.responder = (r) async {
        if (r.path == '/admin/external/browse') {
          final path = r.query?['path'];
          if (path == null) {
            return {
              'disks': [diskJson('/mnt/d'), diskJson('/mnt/e')],
            };
          }
          if (path == '/mnt/d') {
            return {
              'folders': [
                {'name': 'Antigas', 'path': '/mnt/d/Antigas'},
                {'name': 'Outras', 'path': '/mnt/d/Outras'},
              ],
            };
          }
          if (path == '/mnt/d/Antigas') {
            return {
              'folders': [
                {'name': '2019', 'path': '/mnt/d/Antigas/2019'},
              ],
            };
          }
          return {'folders': <dynamic>[]};
        }
        if (r.method == 'POST') {
          if (failCreate) throw _error;
          final d = r.data as Map;
          return {
            'folder': folderJson(
              name: d['name'] as String,
              path: d['path'] as String,
              everyone: d['everyone'] as String,
            ),
          };
        }
        if (r.path == '/users') {
          return {'users': <dynamic>[]};
        }
        return {'folders': <dynamic>[]};
      };
    }

    Future<void> pumpList(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(home: ExternalFoldersScreen(repository: repo)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Juntar pasta'));
      await tester.pumpAndSettle();
    }

    testWidgets('começa pelos discos, com o espaço livre', (tester) async {
      server();
      await pumpList(tester);
      expect(find.text('Escolhe o disco'), findsOneWidget);
      expect(find.text('/mnt/d'), findsOneWidget);
      expect(find.text('/mnt/e'), findsOneWidget);
      expect(find.text('400 MB livres de 1000 MB'), findsNWidgets(2));
      // Ainda não há pasta escolhida.
      expect(find.text('Usar esta pasta'), findsNothing);
    });

    testWidgets('entrar no disco mostra as subpastas e "Usar esta pasta"', (
      tester,
    ) async {
      server();
      await pumpList(tester);
      await tester.tap(find.text('/mnt/d'));
      await tester.pumpAndSettle();
      expect(api.requests.last.query, {'path': '/mnt/d'});
      expect(find.text('Antigas'), findsOneWidget);
      expect(find.text('Outras'), findsOneWidget);
      expect(find.text('Usar esta pasta'), findsOneWidget);
    });

    testWidgets('pasta sem subpastas explica', (tester) async {
      server();
      await pumpList(tester);
      await tester.tap(find.text('/mnt/d'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Outras'));
      await tester.pumpAndSettle();
      expect(find.text('Não há subpastas aqui.'), findsOneWidget);
      expect(find.text('Usar esta pasta'), findsOneWidget);
    });

    testWidgets('voltar atrás sobe uma pasta, até aos discos', (tester) async {
      server();
      await pumpList(tester);
      await tester.tap(find.text('/mnt/d'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Antigas'));
      await tester.pumpAndSettle();
      expect(find.text('2019'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Antigas'), findsOneWidget);
      expect(find.text('Outras'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Escolhe o disco'), findsOneWidget);
      expect(find.byType(FolderBrowserScreen), findsOneWidget);
    });

    testWidgets('erro ao listar mostra a mensagem', (tester) async {
      api.responder = (r) async => r.path == '/admin/external/browse'
          ? throw const ApiException(
              code: 'FILE_NOT_FOUND',
              message: 'A pasta não existe',
              statusCode: 404,
            )
          : {'folders': <dynamic>[]};
      await pumpList(tester);
      expect(find.text('A pasta não existe'), findsOneWidget);
    });

    testWidgets(
      'disco -> subpasta -> "Usar esta pasta" -> nome sugerido -> cria',
      (tester) async {
        server();
        await pumpList(tester);
        await tester.tap(find.text('/mnt/d'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Antigas'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Usar esta pasta'));
        await tester.pumpAndSettle();

        // Diálogo com o caminho e o nome sugerido (a última parte do caminho).
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(find.text('/mnt/d/Antigas'), findsOneWidget);
        expect(find.widgetWithText(TextField, 'Antigas'), findsOneWidget);
        expect(
          find.text('Os ficheiros não saem do sítio nem são copiados.'),
          findsOneWidget,
        );

        await tester.tap(find.widgetWithText(FilledButton, 'Juntar'));
        await tester.pumpAndSettle();

        final post = sent('POST').single;
        expect(post.path, '/admin/external');
        expect(post.data, {
          'name': 'Antigas',
          'path': '/mnt/d/Antigas',
          'everyone': 'none',
        });
        // Depois de criar, abre o ecrã da pasta para escolher quem a vê.
        expect(find.byType(ExternalFolderScreen), findsOneWidget);
      },
    );

    testWidgets('o nome pode ser mudado e "todos podem ver" escolhido', (
      tester,
    ) async {
      server();
      await pumpList(tester);
      await tester.tap(find.text('/mnt/d'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Usar esta pasta'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Fotos do Paulo');
      await tester.tap(find.text('Só quem eu escolher'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Todos podem ver').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Juntar'));
      await tester.pumpAndSettle();

      expect(sent('POST').single.data, {
        'name': 'Fotos do Paulo',
        'path': '/mnt/d',
        'everyone': 'view',
      });
    });

    testWidgets('cancelar o diálogo não cria nada', (tester) async {
      server();
      await pumpList(tester);
      await tester.tap(find.text('/mnt/d'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Usar esta pasta'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Cancelar'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(sent('POST'), isEmpty);
      expect(find.byType(ExternalFolderScreen), findsNothing);
    });

    testWidgets('erro do servidor aparece no diálogo, que fica aberto', (
      tester,
    ) async {
      server(failCreate: true);
      await pumpList(tester);
      await tester.tap(find.text('/mnt/d'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Usar esta pasta'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Juntar'));
      await tester.pumpAndSettle();
      expect(find.text('Essa pasta já foi juntada'), findsOneWidget);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.byType(ExternalFolderScreen), findsNothing);
      // O botão volta a ficar ativo para tentar de novo.
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Juntar'),
      );
      expect(button.onPressed, isNotNull);
    });
  });

  group('ecrã de uma pasta', () {
    ExternalFolder folder({
      String everyone = 'none',
      bool available = true,
      List<Map<String, dynamic>> access = const [],
    }) => ExternalFolder.fromJson(
      folderJson(everyone: everyone, available: available, access: access),
    );

    /// Servidor falso que guarda o estado: PUT atualiza a pasta devolvida.
    void server({
      String everyone = 'none',
      List<Map<String, dynamic>> access = const [],
    }) {
      var currentEveryone = everyone;
      final currentAccess = [...access];
      api.responder = (r) async {
        if (r.path == '/users') {
          return {
            'users': [
              {'id': 1, 'username': 'paulo', 'role': 'admin'},
              {'id': 2, 'username': 'ana', 'role': 'user'},
              {'id': 3, 'username': 'rui', 'role': 'user'},
            ],
          };
        }
        if (r.method == 'PUT' && r.path == '/admin/external/4') {
          currentEveryone = (r.data as Map)['everyone'] as String;
        }
        if (r.method == 'PUT' && r.path.contains('/access/')) {
          final userId = int.parse(r.path.split('/').last);
          currentAccess.removeWhere((a) => a['userId'] == userId);
          final canEdit = (r.data as Map)['canEdit'];
          if (canEdit != null) {
            currentAccess.add({
              'userId': userId,
              'username': userId == 2 ? 'ana' : 'rui',
              'canEdit': canEdit,
            });
          }
        }
        return {
          'folder': folderJson(
            everyone: currentEveryone,
            access: currentAccess,
          ),
        };
      };
    }

    Future<void> pumpFolder(
      WidgetTester tester,
      ExternalFolder f, {
      bool viaList = false,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: viaList
              ? ExternalFoldersScreen(repository: repo)
              : ExternalFolderScreen(repository: repo, folder: f),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('mostra o nome, o caminho e as pessoas da cloud', (
      tester,
    ) async {
      server();
      await pumpFolder(tester, folder());
      expect(find.text('Fotos'), findsOneWidget);
      expect(find.text('/mnt/d/Fotos'), findsOneWidget);
      expect(find.text('Todas as pessoas'), findsOneWidget);
      expect(find.text('Pessoa a pessoa'), findsOneWidget);
      for (final u in ['paulo', 'ana', 'rui']) {
        expect(find.text(u), findsOneWidget);
      }
      expect(find.text('Sem acesso'), findsNWidgets(3));
      expect(find.text('O disco desta pasta não está ligado.'), findsNothing);
    });

    testWidgets('mostra o acesso atual de cada pessoa', (tester) async {
      server();
      await pumpFolder(
        tester,
        folder(
          access: [
            {'userId': 2, 'username': 'ana', 'canEdit': true},
            {'userId': 3, 'username': 'rui', 'canEdit': false},
          ],
        ),
      );
      Finder inRow(String user, String text) => find.descendant(
        of: find.widgetWithText(ListTile, user),
        matching: find.text(text),
      );
      expect(inRow('ana', 'pode editar'), findsOneWidget);
      expect(inRow('rui', 'só ver'), findsOneWidget);
      expect(inRow('paulo', 'Sem acesso'), findsOneWidget);
    });

    testWidgets('disco desligado: avisa', (tester) async {
      server();
      await pumpFolder(tester, folder(available: false));
      expect(find.text('O disco desta pasta não está ligado.'), findsOneWidget);
    });

    testWidgets('mostra um indicador enquanto carrega as pessoas', (
      tester,
    ) async {
      final completer = Completer<Map<String, dynamic>>();
      api.responder = (_) => completer.future;
      await tester.pumpWidget(
        MaterialApp(
          home: ExternalFolderScreen(repository: repo, folder: folder()),
        ),
      );
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      completer.complete({'users': <dynamic>[]});
      await tester.pumpAndSettle();
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('muda "Todas as pessoas" para "Todos podem editar"', (
      tester,
    ) async {
      server();
      await pumpFolder(tester, folder());
      await tester.tap(find.text('Só quem eu escolher'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Todos podem editar').last);
      await tester.pumpAndSettle();

      final put = sent('PUT').single;
      expect(put.path, '/admin/external/4');
      expect(put.data, {'everyone': 'edit'});
      // O ecrã passa a mostrar o valor devolvido pelo servidor.
      expect(find.text('Todos podem editar'), findsOneWidget);
    });

    testWidgets('dá "pode editar" a uma pessoa', (tester) async {
      server();
      await pumpFolder(tester, folder());
      await tester.tap(
        find.descendant(
          of: find.widgetWithText(ListTile, 'ana'),
          matching: find.text('Sem acesso'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('pode editar').last);
      await tester.pumpAndSettle();

      final put = sent('PUT').single;
      expect(put.path, '/admin/external/4/access/2');
      expect(put.data, {'canEdit': true});
      expect(
        find.descendant(
          of: find.widgetWithText(ListTile, 'ana'),
          matching: find.text('pode editar'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('dá "só ver" a uma pessoa', (tester) async {
      server();
      await pumpFolder(tester, folder());
      await tester.tap(
        find.descendant(
          of: find.widgetWithText(ListTile, 'rui'),
          matching: find.text('Sem acesso'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('só ver').last);
      await tester.pumpAndSettle();
      final put = sent('PUT').single;
      expect(put.path, '/admin/external/4/access/3');
      expect(put.data, {'canEdit': false});
    });

    testWidgets('"Sem acesso" retira o acesso (canEdit null)', (tester) async {
      final access = [
        {'userId': 2, 'username': 'ana', 'canEdit': true},
      ];
      server(access: access);
      await pumpFolder(tester, folder(access: access));
      await tester.tap(
        find.descendant(
          of: find.widgetWithText(ListTile, 'ana'),
          matching: find.text('pode editar'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sem acesso').last);
      await tester.pumpAndSettle();
      final put = sent('PUT').single;
      expect(put.path, '/admin/external/4/access/2');
      expect((put.data as Map)['canEdit'], isNull);
      expect(find.text('Sem acesso'), findsNWidgets(3));
    });

    testWidgets('erro ao mudar o acesso aparece no ecrã', (tester) async {
      server();
      await pumpFolder(tester, folder());
      api.responder = (_) async => throw const ApiException(
        code: 'USER_NOT_FOUND',
        message: 'Utilizador não encontrado',
        statusCode: 404,
      );
      await tester.tap(
        find.descendant(
          of: find.widgetWithText(ListTile, 'ana'),
          matching: find.text('Sem acesso'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('pode editar').last);
      await tester.pumpAndSettle();
      expect(find.text('Utilizador não encontrado'), findsOneWidget);
    });

    testWidgets('tirar da cloud pede confirmação e só depois remove', (
      tester,
    ) async {
      server();
      await pumpFolder(tester, folder());
      await tester.tap(find.byTooltip('Tirar da cloud'));
      await tester.pumpAndSettle();

      expect(find.text('Tirar a pasta da cloud?'), findsOneWidget);
      expect(
        find.text(
          'Deixa de aparecer na cloud. Os ficheiros em /mnt/d/Fotos ficam como estão.',
        ),
        findsOneWidget,
      );
      expect(sent('DELETE'), isEmpty);

      await tester.tap(find.widgetWithText(FilledButton, 'Tirar da cloud'));
      await tester.pumpAndSettle();
      final del = sent('DELETE').single;
      expect(del.path, '/admin/external/4');
    });

    testWidgets('cancelar a confirmação não remove nada', (tester) async {
      server();
      await pumpFolder(tester, folder());
      await tester.tap(find.byTooltip('Tirar da cloud'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Cancelar'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(sent('DELETE'), isEmpty);
      expect(find.byType(ExternalFolderScreen), findsOneWidget);
    });

    testWidgets('depois de tirar, volta à lista que já não tem a pasta', (
      tester,
    ) async {
      var removed = false;
      api.responder = (r) async {
        if (r.path == '/users') return {'users': <dynamic>[]};
        if (r.method == 'DELETE') {
          removed = true;
          return {};
        }
        return {
          'folders': removed ? <dynamic>[] : [folderJson()],
        };
      };
      await pumpFolder(tester, folder(), viaList: true);
      await tester.tap(find.text('Fotos'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Tirar da cloud'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Tirar da cloud'));
      await tester.pumpAndSettle();

      expect(find.byType(ExternalFolderScreen), findsNothing);
      expect(find.text('Ainda não juntaste nenhuma pasta.'), findsOneWidget);
    });

    testWidgets('erro ao tirar da cloud aparece e o ecrã fica', (tester) async {
      server();
      await pumpFolder(tester, folder());
      api.responder = (_) async => throw const ApiException(
        code: 'SHARE_NOT_FOUND',
        message: 'Pasta não encontrada',
        statusCode: 404,
      );
      await tester.tap(find.byTooltip('Tirar da cloud'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Tirar da cloud'));
      await tester.pumpAndSettle();
      expect(find.text('Pasta não encontrada'), findsOneWidget);
      expect(find.byType(ExternalFolderScreen), findsOneWidget);
    });
  });
}
