import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/files/file_entry.dart';
import 'package:meu_cloud/features/requests/requests_repository.dart';
import 'package:meu_cloud/features/requests/requests_screens.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_file_picker.dart';
import '../../helpers/request_json.dart';

void main() {
  late FakeApiClient api;
  late FileRequestsRepository requests;
  String? copied;

  setUp(() {
    api = FakeApiClient(); // baseUrl http://fake
    requests = FileRequestsRepository(api);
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

  group('CreateRequestDialog', () {
    Future<void> open(
      WidgetTester tester, {
      Space space = Space.personal,
    }) async {
      mockClipboard(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => CreateRequestDialog(
                    requests: requests,
                    space: space,
                    path: 'docs/Casamento',
                    folderName: 'Casamento',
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

    TextField titleField(WidgetTester tester) =>
        tester.widget<TextField>(find.byType(TextField).first);

    testWidgets('mostra o nome da pasta no título e como título sugerido', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('Pedir ficheiros para "Casamento"'), findsOneWidget);
      expect(titleField(tester).controller!.text, 'Casamento');
    });

    testWidgets('num telemóvel (400x800) o formulário cabe sem overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await open(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('7 dias escolhido por defeito', (tester) async {
      await open(tester);
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '7 dias'))
            .selected,
        isTrue,
      );
    });

    testWidgets('título vazio: mostra erro e não faz pedidos', (tester) async {
      await open(tester);
      await tester.enterText(find.byType(TextField).first, '   ');
      await tester.tap(find.text('Criar link'));
      await tester.pumpAndSettle();
      expect(find.text('Escreve um título'), findsOneWidget);
      expect(api.requests, isEmpty);
    });

    testWidgets(
      'cria com título, validade e password escolhidos, e mostra o link',
      (tester) async {
        api.responder = (_) async => {
          'request': requestJson(path: 'docs/Casamento', hasPassword: true),
        };
        await open(tester);
        await tester.enterText(find.byType(TextField).first, '  Fotos do dia ');
        await tester.tap(find.text('30 dias'));
        await tester.enterText(find.byType(TextField).last, 'gato');
        await tester.tap(find.text('Criar link'));
        await tester.pumpAndSettle();

        final sent = api.requests.single;
        expect(sent.path, '/file-requests');
        expect(sent.query, {'space': 'personal'});
        expect(sent.data, {
          'path': 'docs/Casamento',
          'title': 'Fotos do dia',
          'expiresInDays': 30,
          'password': 'gato',
        });
        expect(find.text('http://fake/r/1.abc'), findsOneWidget);
        expect(find.textContaining('Desativas o link'), findsOneWidget);
        // Já não mostra o formulário.
        expect(find.byType(TextField), findsNothing);
      },
    );

    testWidgets('no espaço partilhado envia space=shared', (tester) async {
      api.responder = (_) async => {'request': requestJson(space: 'shared')};
      await open(tester, space: Space.shared);
      await tester.tap(find.text('Criar link'));
      await tester.pumpAndSettle();
      expect(api.requests.single.query, {'space': 'shared'});
    });

    testWidgets('sem password não a envia', (tester) async {
      api.responder = (_) async => {'request': requestJson()};
      await open(tester);
      await tester.tap(find.text('Criar link'));
      await tester.pumpAndSettle();
      expect(
        (api.requests.single.data! as Map).containsKey('password'),
        isFalse,
      );
    });

    testWidgets('"Copiar link" copia o endereço e avisa', (tester) async {
      api.responder = (_) async => {'request': requestJson()};
      await open(tester);
      await tester.tap(find.text('Criar link'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copiar link'));
      await tester.pumpAndSettle();
      expect(copied, 'http://fake/r/1.abc');
      expect(find.text('Link copiado'), findsOneWidget);
    });

    testWidgets('"Fechar" fecha o diálogo depois de criar', (tester) async {
      api.responder = (_) async => {'request': requestJson()};
      await open(tester);
      await tester.tap(find.text('Criar link'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fechar'));
      await tester.pumpAndSettle();
      expect(find.byType(CreateRequestDialog), findsNothing);
    });

    testWidgets('"Cancelar" fecha sem criar nada', (tester) async {
      await open(tester);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(find.byType(CreateRequestDialog), findsNothing);
      expect(api.requests, isEmpty);
    });

    testWidgets('erro do servidor aparece no diálogo e deixa tentar de novo', (
      tester,
    ) async {
      api.responder = (_) async => throw const ApiException(
        code: 'FILE_NOT_FOUND',
        message: 'Ficheiro ou pasta não encontrado',
        statusCode: 404,
      );
      await open(tester);
      await tester.tap(find.text('Criar link'));
      await tester.pumpAndSettle();
      expect(find.text('Ficheiro ou pasta não encontrado'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Criar link'),
            )
            .onPressed,
        isNotNull,
      );
    });
  });

  group('MyRequestsScreen', () {
    Future<void> pump(WidgetTester tester) async {
      mockClipboard(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: MyRequestsScreen(
            requests: requests,
            now: () => DateTime.utc(2026, 11, 27),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('mostra o indicador de carregamento enquanto espera', (
      tester,
    ) async {
      final done = Completer<Map<String, dynamic>>();
      api.responder = (_) => done.future;
      mockClipboard(tester);
      await tester.pumpWidget(
        MaterialApp(home: MyRequestsScreen(requests: requests)),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      done.complete({'requests': <Object>[]});
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('sem pedidos: explica como criar', (tester) async {
      api.responder = (_) async => {'requests': <Object>[]};
      await pump(tester);
      expect(find.text('Os meus pedidos'), findsOneWidget);
      expect(
        find.textContaining('Ainda não pediste ficheiros'),
        findsOneWidget,
      );
    });

    testWidgets('erro ao carregar mostra a mensagem', (tester) async {
      api.responder = (_) async => throw const ApiException(
        code: 'NETWORK',
        message: 'Sem ligação',
        statusCode: 0,
      );
      await pump(tester);
      expect(find.text('Sem ligação'), findsOneWidget);
    });

    testWidgets('lista pastas, espaço, e se tem password', (tester) async {
      api.responder = (_) async => {
        'requests': [
          requestJson(hasPassword: true),
          requestJson(id: 2, title: 'Equipa', space: 'shared', path: 'Docs'),
        ],
      };
      await pump(tester);
      expect(find.text('Fotos'), findsOneWidget);
      expect(find.text('Pessoal/Casamento · com password'), findsOneWidget);
      expect(find.text('Equipa'), findsOneWidget);
      expect(find.textContaining('/Docs'), findsOneWidget);
    });

    testWidgets('expirado: marcado, desativado e sem botão de copiar', (
      tester,
    ) async {
      api.responder = (_) async => {
        'requests': [
          requestJson(
            id: 2,
            title: 'Velho',
            expiresAt: '2026-11-20T00:00:00.000Z',
          ),
        ],
      };
      await pump(tester);
      expect(find.text('Pessoal/Casamento · expirado'), findsOneWidget);
      expect(tester.widget<ListTile>(find.byType(ListTile)).enabled, isFalse);
      expect(find.byTooltip('Copiar link'), findsNothing);
      // Mas ainda se pode desativar.
      expect(find.byTooltip('Desativar'), findsOneWidget);
    });

    testWidgets('copiar um pedido ativo copia o link', (tester) async {
      api.responder = (_) async => {
        'requests': [requestJson(id: 3)],
      };
      await pump(tester);
      await tester.tap(find.byTooltip('Copiar link'));
      await tester.pumpAndSettle();
      expect(copied, 'http://fake/r/3.abc');
      expect(find.text('Link copiado'), findsOneWidget);
    });

    testWidgets('desativar pede confirmação, apaga e recarrega a lista', (
      tester,
    ) async {
      var revoked = false;
      api.responder = (r) async {
        if (r.method == 'DELETE') {
          revoked = true;
          return {};
        }
        return {
          'requests': revoked ? <Object>[] : [requestJson()],
        };
      };
      await pump(tester);
      await tester.tap(find.byTooltip('Desativar'));
      await tester.pumpAndSettle();
      expect(find.text('Desativar o pedido?'), findsOneWidget);
      expect(
        find.textContaining('O link de "Fotos" deixa de funcionar'),
        findsOneWidget,
      );
      // Ainda não apagou.
      expect(api.requests.where((r) => r.method == 'DELETE'), isEmpty);

      await tester.tap(find.widgetWithText(FilledButton, 'Desativar'));
      await tester.pumpAndSettle();
      expect(
        api.requests.where((r) => r.method == 'DELETE').single.path,
        '/file-requests/1',
      );
      expect(find.text('Pedido desativado'), findsOneWidget);
      expect(
        find.textContaining('Ainda não pediste ficheiros'),
        findsOneWidget,
      );
    });

    testWidgets('cancelar a confirmação não apaga nada', (tester) async {
      api.responder = (_) async => {
        'requests': [requestJson()],
      };
      await pump(tester);
      await tester.tap(find.byTooltip('Desativar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(api.requests.where((r) => r.method == 'DELETE'), isEmpty);
      expect(find.text('Fotos'), findsOneWidget);
    });

    testWidgets('erro ao desativar mostra a mensagem e mantém o pedido', (
      tester,
    ) async {
      api.responder = (r) async {
        if (r.method == 'DELETE') {
          throw const ApiException(
            code: 'REQUEST_NOT_FOUND',
            message: 'Pedido não encontrado',
            statusCode: 404,
          );
        }
        return {
          'requests': [requestJson()],
        };
      };
      await pump(tester);
      await tester.tap(find.byTooltip('Desativar'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Desativar'));
      await tester.pumpAndSettle();
      expect(find.text('Pedido não encontrado'), findsOneWidget);
      expect(find.text('Fotos'), findsOneWidget);
    });
  });

  group('PublicRequestScreen', () {
    late PublicRequestClient client;
    late FakeFilePicker picker;
    List<PlatformFile> picked = [];

    setUp(() {
      client = PublicRequestClient(api, '1.abc');
      picker = FakeFilePicker();
      picked = [FakePlatformFile('foto.jpg', Uri.file('/tmp/foto.jpg'))];
    });

    Future<void> pump(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: PublicRequestScreen(
            client: client,
            pickFiles: () async {
              picker.calls++;
              return picked;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Map<String, dynamic> info({bool needsPassword = false}) => {
      'title': 'Fotos do casamento',
      'owner': 'ana',
      'needsPassword': needsPassword,
    };

    testWidgets('mostra o carregamento enquanto pede a informação', (
      tester,
    ) async {
      final done = Completer<Map<String, dynamic>>();
      api.responder = (_) => done.future;
      await tester.pumpWidget(
        MaterialApp(home: PublicRequestScreen(client: client)),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      done.complete(info());
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('carrega e mostra título, quem pediu e o botão de enviar', (
      tester,
    ) async {
      api.responder = (_) async => info();
      await pump(tester);
      expect(api.requests.single.path, '/public/requests/1.abc');
      expect(find.text('Fotos do casamento'), findsOneWidget);
      expect(find.text('Pedido por ana'), findsOneWidget);
      expect(find.text('Escolher ficheiros e enviar'), findsOneWidget);
      expect(find.text('O teu nome (opcional)'), findsOneWidget);
    });

    testWidgets('link inválido ou expirado: mostra a mensagem do servidor', (
      tester,
    ) async {
      api.responder = (_) async => throw const ApiException(
        code: 'REQUEST_NOT_FOUND',
        message: 'Pedido não encontrado ou expirado',
        statusCode: 404,
      );
      await pump(tester);
      expect(find.text('Pedido não encontrado ou expirado'), findsOneWidget);
      expect(find.text('Escolher ficheiros e enviar'), findsNothing);
    });

    testWidgets('com password: pede-a em vez do formulário de envio', (
      tester,
    ) async {
      api.responder = (_) async => info(needsPassword: true);
      await pump(tester);
      expect(
        find.text('Este pedido está protegido por password.'),
        findsOneWidget,
      );
      expect(find.text('Escolher ficheiros e enviar'), findsNothing);
    });

    testWidgets('password errada mostra o erro; a certa mostra o formulário', (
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
          return {'access': 'ACESSO'};
        }
        return info(needsPassword: !unlocked);
      };
      await pump(tester);

      await tester.enterText(find.byType(TextField), 'cão');
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Password errada'), findsOneWidget);
      expect(find.text('Escolher ficheiros e enviar'), findsNothing);

      await tester.enterText(find.byType(TextField), 'gato');
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Password errada'), findsNothing);
      expect(find.text('Escolher ficheiros e enviar'), findsOneWidget);
      // Depois de desbloquear, a informação foi pedida com o acesso.
      expect(api.requests.last.query, {'access': 'ACESSO'});
    });

    testWidgets('submeter a password com Enter também desbloqueia', (
      tester,
    ) async {
      var unlocked = false;
      api.responder = (r) async {
        if (r.path.endsWith('/unlock')) {
          unlocked = true;
          return {'access': 'A'};
        }
        return info(needsPassword: !unlocked);
      };
      await pump(tester);
      await tester.enterText(find.byType(TextField), 'gato');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Escolher ficheiros e enviar'), findsOneWidget);
    });

    testWidgets('enviar: mostra o progresso e depois "recebido(s)"', (
      tester,
    ) async {
      final done = Completer<Map<String, dynamic>>();
      api.responder = (r) {
        if (r.method == 'UPLOAD') return done.future;
        return Future.value(info());
      };
      await pump(tester);
      await tester.tap(find.text('Escolher ficheiros e enviar'));
      await tester.pump();
      await tester.pump();

      expect(picker.calls, 1);
      expect(find.text('A enviar'), findsOneWidget);
      expect(find.text('Escolher ficheiros e enviar'), findsNothing);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        0,
      );

      api.lastOnProgress!(5, 10);
      await tester.pump();
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        0.5,
      );

      done.complete({
        'received': ['foto.jpg'],
      });
      await tester.pumpAndSettle();
      expect(find.text('1 ficheiro(s) recebido(s). Obrigado!'), findsOneWidget);
      expect(find.text('A enviar'), findsNothing);
      expect(find.text('Escolher ficheiros e enviar'), findsOneWidget);
    });

    testWidgets('enviar usa o nome escrito em "from" e o acesso da password', (
      tester,
    ) async {
      var unlocked = false;
      api.responder = (r) async {
        if (r.path.endsWith('/unlock')) {
          unlocked = true;
          return {'access': 'ACESSO'};
        }
        if (r.method == 'UPLOAD') {
          return {
            'received': ['foto.jpg', 'foto (1).jpg'],
          };
        }
        return info(needsPassword: !unlocked);
      };
      picked = [
        FakePlatformFile('foto.jpg', Uri.file('/tmp/foto.jpg')),
        FakePlatformFile('foto2.jpg', Uri.file('/tmp/foto2.jpg')),
      ];
      await pump(tester);
      await tester.enterText(find.byType(TextField), 'gato');
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), ' Tia Maria ');
      await tester.tap(find.text('Escolher ficheiros e enviar'));
      await tester.pumpAndSettle();

      final upload = api.requests.singleWhere((r) => r.method == 'UPLOAD');
      expect(upload.path, '/public/requests/1.abc/upload');
      expect(upload.query, {'access': 'ACESSO', 'from': 'Tia Maria'});
      expect(upload.data as List, hasLength(2));
      expect(find.text('2 ficheiro(s) recebido(s). Obrigado!'), findsOneWidget);
    });

    testWidgets('cancelar a escolha de ficheiros não envia nada', (
      tester,
    ) async {
      api.responder = (_) async => info();
      picked = [];
      await pump(tester);
      await tester.tap(find.text('Escolher ficheiros e enviar'));
      await tester.pumpAndSettle();
      expect(picker.calls, 1);
      expect(api.requests.where((r) => r.method == 'UPLOAD'), isEmpty);
      expect(find.textContaining('recebido(s)'), findsNothing);
    });

    testWidgets(
      'erro do servidor ao enviar: mostra a mensagem, sem "recebidos"',
      (tester) async {
        api.responder = (r) async {
          if (r.method == 'UPLOAD') {
            throw const ApiException(
              code: 'QUOTA_EXCEEDED',
              message: 'Sem espaço no destino',
              statusCode: 413,
            );
          }
          return info();
        };
        await pump(tester);
        await tester.tap(find.text('Escolher ficheiros e enviar'));
        await tester.pumpAndSettle();
        expect(find.text('Sem espaço no destino'), findsOneWidget);
        expect(find.textContaining('recebido(s)'), findsNothing);
        // Volta a poder enviar.
        expect(find.text('Escolher ficheiros e enviar'), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsNothing);
      },
    );

    testWidgets('um envio com sucesso limpa o erro anterior', (tester) async {
      var fail = true;
      api.responder = (r) async {
        if (r.method == 'UPLOAD') {
          if (fail) {
            throw const ApiException(
              code: 'X',
              message: 'Falhou',
              statusCode: 500,
            );
          }
          return {
            'received': ['foto.jpg'],
          };
        }
        return info();
      };
      await pump(tester);
      await tester.tap(find.text('Escolher ficheiros e enviar'));
      await tester.pumpAndSettle();
      expect(find.text('Falhou'), findsOneWidget);

      fail = false;
      await tester.tap(find.text('Escolher ficheiros e enviar'));
      await tester.pumpAndSettle();
      expect(find.text('Falhou'), findsNothing);
      expect(find.text('1 ficheiro(s) recebido(s). Obrigado!'), findsOneWidget);
    });
  });
}
