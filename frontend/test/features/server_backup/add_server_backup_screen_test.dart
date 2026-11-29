import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/server_backup/add_server_backup_screen.dart';
import 'package:meu_cloud/features/server_backup/server_backup_repository.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/server_backup_json.dart';

const _wrongPassword = ApiException(
  code: 'BACKUP_WRONG_PASSWORD',
  message: 'A password não é a deste backup',
  statusCode: 400,
);

void main() {
  late FakeApiClient api;
  bool existing = false;
  bool? popped;

  setUp(() {
    api = FakeApiClient();
    existing = false;
    popped = null;
    api.responder = (_) async => {
      'target': backupTargetJson(snapshots: existing ? 3 : 0),
      'existing': existing,
    };
  });

  /// Abre o ecrã a partir de um botão (para apanhar o valor com que fecha).
  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                popped = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) => AddServerBackupScreen(
                      backup: ServerBackupRepository(api),
                    ),
                  ),
                );
              },
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  Future<void> type(WidgetTester tester, String label, String text) async {
    await tester.enterText(field(label), text);
  }

  Future<void> choose(WidgetTester tester, String kind) async {
    await tester.tap(find.text(kind));
    await tester.pumpAndSettle();
  }

  Future<void> fillPassword(
    WidgetTester tester, {
    String password = 'password-comprida',
    String? repeat,
    bool confirm = true,
  }) async {
    await type(tester, 'Password (mín. 10 caracteres)', password);
    await type(tester, 'Repetir a password', repeat ?? password);
    if (confirm) {
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
    }
  }

  Future<void> submit(WidgetTester tester) async {
    await tester.tap(find.text('Ligar e guardar'));
    await tester.pumpAndSettle();
  }

  Map<String, dynamic> body() =>
      (api.requests.singleWhere((r) => r.method == 'POST').data
          as Map<String, dynamic>);

  group('campos por tipo', () {
    testWidgets('por defeito é nuvem (S3) com a pasta "meu-cloud"', (
      tester,
    ) async {
      await pumpScreen(tester);
      expect(field('Endpoint'), findsOneWidget);
      expect(field('Região'), findsOneWidget);
      expect(field('Bucket'), findsOneWidget);
      expect(field('Access key ID'), findsOneWidget);
      expect(field('Secret access key'), findsOneWidget);
      expect(field('Pasta no servidor'), findsNothing);
      expect(field('Servidor'), findsNothing);
      final prefix = tester.widget<TextFormField>(
        field('Pasta dentro do bucket'),
      );
      expect(prefix.controller?.text, 'meu-cloud');
    });

    testWidgets('pasta/disco mostra só o caminho', (tester) async {
      await pumpScreen(tester);
      await choose(tester, 'Pasta/disco');
      expect(field('Pasta no servidor'), findsOneWidget);
      expect(field('Bucket'), findsNothing);
      expect(field('Servidor'), findsNothing);
    });

    testWidgets(
      'SFTP mostra servidor, porta (22), utilizador, password e chave',
      (tester) async {
        await pumpScreen(tester);
        await choose(tester, 'SFTP');
        expect(field('Servidor'), findsOneWidget);
        expect(
          tester.widget<TextFormField>(field('Porta')).controller?.text,
          '22',
        );
        expect(field('Utilizador'), findsOneWidget);
        expect(field('Password SSH'), findsOneWidget);
        expect(field('Ou chave privada SSH'), findsOneWidget);
        expect(field('Pasta no servidor SFTP'), findsOneWidget);
        expect(field('Bucket'), findsNothing);
      },
    );

    testWidgets('o texto de ajuda muda com o tipo', (tester) async {
      await pumpScreen(tester);
      expect(find.textContaining('Backblaze B2'), findsOneWidget);
      await choose(tester, 'Pasta/disco');
      expect(find.textContaining('disco USB'), findsOneWidget);
      await choose(tester, 'SFTP');
      expect(find.textContaining('Raspberry Pi'), findsOneWidget);
    });

    testWidgets('as passwords ficam escondidas', (tester) async {
      await pumpScreen(tester);
      EditableText editable(String label) => tester.widget<EditableText>(
        find.descendant(of: field(label), matching: find.byType(EditableText)),
      );
      expect(editable('Secret access key').obscureText, isTrue);
      expect(editable('Password (mín. 10 caracteres)').obscureText, isTrue);
      expect(editable('Repetir a password').obscureText, isTrue);
      expect(editable('Bucket').obscureText, isFalse);
    });
  });

  group('validação', () {
    testWidgets('formulário vazio mostra os campos obrigatórios e não envia', (
      tester,
    ) async {
      await pumpScreen(tester);
      await submit(tester);
      expect(
        find.text('Obrigatório'),
        findsNWidgets(4),
      ); // nome, bucket, 2 chaves
      expect(find.text('Pelo menos 10 caracteres'), findsOneWidget);
      expect(api.requests, isEmpty);
    });

    testWidgets('pasta sem caminho é obrigatória', (tester) async {
      await pumpScreen(tester);
      await choose(tester, 'Pasta/disco');
      await type(tester, 'Nome', 'USB');
      await fillPassword(tester);
      await submit(tester);
      expect(find.text('Obrigatório'), findsOneWidget);
      expect(api.requests, isEmpty);
    });

    testWidgets('SFTP exige servidor e utilizador', (tester) async {
      await pumpScreen(tester);
      await choose(tester, 'SFTP');
      await type(tester, 'Nome', 'Pi');
      await fillPassword(tester);
      await submit(tester);
      expect(find.text('Obrigatório'), findsNWidgets(2));
      expect(api.requests, isEmpty);
    });

    testWidgets('nome só com espaços conta como vazio', (tester) async {
      await pumpScreen(tester);
      await choose(tester, 'Pasta/disco');
      await type(tester, 'Nome', '   ');
      await type(tester, 'Pasta no servidor', '/mnt/usb');
      await fillPassword(tester);
      await submit(tester);
      expect(find.text('Obrigatório'), findsOneWidget);
      expect(api.requests, isEmpty);
    });

    testWidgets('password com 9 caracteres é recusada', (tester) async {
      await pumpScreen(tester);
      await choose(tester, 'Pasta/disco');
      await type(tester, 'Nome', 'USB');
      await type(tester, 'Pasta no servidor', '/mnt/usb');
      await fillPassword(tester, password: '123456789');
      await submit(tester);
      expect(find.text('Pelo menos 10 caracteres'), findsOneWidget);
      expect(api.requests, isEmpty);
    });

    testWidgets('password com 10 caracteres é aceite', (tester) async {
      await pumpScreen(tester);
      await choose(tester, 'Pasta/disco');
      await type(tester, 'Nome', 'USB');
      await type(tester, 'Pasta no servidor', '/mnt/usb');
      await fillPassword(tester, password: '1234567890');
      await submit(tester);
      expect(find.text('Pelo menos 10 caracteres'), findsNothing);
      expect(api.requests, hasLength(1));
    });

    testWidgets('passwords diferentes mostram o erro e não enviam', (
      tester,
    ) async {
      await pumpScreen(tester);
      await choose(tester, 'Pasta/disco');
      await type(tester, 'Nome', 'USB');
      await type(tester, 'Pasta no servidor', '/mnt/usb');
      await fillPassword(tester, repeat: 'password-diferente');
      await submit(tester);
      expect(find.text('As passwords não coincidem'), findsOneWidget);
      expect(api.requests, isEmpty);
    });

    testWidgets('sem a caixa "guardei a password" não envia e avisa', (
      tester,
    ) async {
      await pumpScreen(tester);
      await choose(tester, 'Pasta/disco');
      await type(tester, 'Nome', 'USB');
      await type(tester, 'Pasta no servidor', '/mnt/usb');
      await fillPassword(tester, confirm: false);
      await submit(tester);
      expect(
        find.text('Confirma que guardaste a password num sítio seguro.'),
        findsOneWidget,
      );
      expect(api.requests, isEmpty);
    });

    testWidgets('marcar a caixa e voltar a ligar envia o pedido', (
      tester,
    ) async {
      await pumpScreen(tester);
      await choose(tester, 'Pasta/disco');
      await type(tester, 'Nome', 'USB');
      await type(tester, 'Pasta no servidor', '/mnt/usb');
      await fillPassword(tester, confirm: false);
      await submit(tester);
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await submit(tester);
      expect(api.requests, hasLength(1));
      expect(
        find.text('Confirma que guardaste a password num sítio seguro.'),
        findsNothing,
      );
    });
  });

  group('envio', () {
    testWidgets('pasta: corpo certo e fecha o ecrã com true', (tester) async {
      await pumpScreen(tester);
      await choose(tester, 'Pasta/disco');
      await type(tester, 'Nome', '  Disco USB  ');
      await type(tester, 'Pasta no servidor', '  /mnt/usb  ');
      await fillPassword(tester);
      await submit(tester);
      final req = api.requests.single;
      expect(req.path, '/admin/backup/targets');
      expect(body(), {
        'name': 'Disco USB',
        'kind': 'folder',
        'settings': {'path': '/mnt/usb'},
        'secrets': <String, String>{},
        'password': 'password-comprida',
        'scheduleHour': 3,
        'keep': 30,
      });
      expect(find.byType(AddServerBackupScreen), findsNothing);
      expect(popped, isTrue);
    });

    testWidgets('s3: definições e chaves no corpo', (tester) async {
      await pumpScreen(tester);
      await type(tester, 'Nome', 'Backblaze');
      await type(tester, 'Endpoint', 'https://s3.exemplo.com');
      await type(tester, 'Região', 'eu-1');
      await type(tester, 'Bucket', 'cofre');
      await type(tester, 'Access key ID', ' AKIA ');
      await type(tester, 'Secret access key', 'segredo');
      await fillPassword(tester);
      await submit(tester);
      expect(body()['kind'], 's3');
      expect(body()['settings'], {
        'endpoint': 'https://s3.exemplo.com',
        'region': 'eu-1',
        'bucket': 'cofre',
        'prefix': 'meu-cloud',
      });
      expect(body()['secrets'], {
        'accessKeyId': 'AKIA',
        'secretAccessKey': 'segredo',
      });
    });

    testWidgets('sftp: porta numérica, segredos só se preenchidos', (
      tester,
    ) async {
      await pumpScreen(tester);
      await choose(tester, 'SFTP');
      await type(tester, 'Nome', 'Pi');
      await type(tester, 'Servidor', 'pi.local');
      await type(tester, 'Porta', '2222');
      await type(tester, 'Utilizador', 'ana');
      await type(tester, 'Password SSH', 'ssh-pw');
      await type(tester, 'Pasta no servidor SFTP', 'bk');
      await fillPassword(tester);
      await submit(tester);
      expect(body()['kind'], 'sftp');
      expect(body()['settings'], {
        'host': 'pi.local',
        'port': 2222,
        'username': 'ana',
        'path': 'bk',
      });
      expect(body()['secrets'], {'password': 'ssh-pw'});
    });

    testWidgets('sftp com porta inválida usa 22 e sem segredos manda vazio', (
      tester,
    ) async {
      await pumpScreen(tester);
      await choose(tester, 'SFTP');
      await type(tester, 'Nome', 'Pi');
      await type(tester, 'Servidor', 'pi.local');
      await type(tester, 'Porta', 'abc');
      await type(tester, 'Utilizador', 'ana');
      await fillPassword(tester);
      await submit(tester);
      expect((body()['settings'] as Map)['port'], 22);
      expect(body()['secrets'], <String, String>{});
    });

    testWidgets('sftp com chave privada envia a chave', (tester) async {
      await pumpScreen(tester);
      await choose(tester, 'SFTP');
      await type(tester, 'Nome', 'Pi');
      await type(tester, 'Servidor', 'pi.local');
      await type(tester, 'Utilizador', 'ana');
      await type(tester, 'Ou chave privada SSH', '-----BEGIN KEY-----');
      await fillPassword(tester);
      await submit(tester);
      expect(body()['secrets'], {'privateKey': '-----BEGIN KEY-----'});
    });

    testWidgets('o horário por defeito é às 03:00 e pode ser "Só à mão"', (
      tester,
    ) async {
      await pumpScreen(tester);
      expect(find.text('Todos os dias às 03:00'), findsOneWidget);
      await choose(tester, 'Pasta/disco');
      await type(tester, 'Nome', 'USB');
      await type(tester, 'Pasta no servidor', '/mnt/usb');
      await fillPassword(tester);
      await tester.tap(find.text('Todos os dias às 03:00'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Só à mão').last);
      await tester.pumpAndSettle();
      await submit(tester);
      expect(body().containsKey('scheduleHour'), isTrue);
      expect(body()['scheduleHour'], isNull);
    });

    testWidgets('durante o envio mostra "A ligar…" e desativa o botão', (
      tester,
    ) async {
      final completer = Completer<Map<String, dynamic>>();
      api.responder = (_) => completer.future;
      await pumpScreen(tester);
      await choose(tester, 'Pasta/disco');
      await type(tester, 'Nome', 'USB');
      await type(tester, 'Pasta no servidor', '/mnt/usb');
      await fillPassword(tester);
      await tester.tap(find.text('Ligar e guardar'));
      await tester.pump();
      expect(find.text('A ligar…'), findsOneWidget);
      final button = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(button.onPressed, isNull);
      completer.complete({'target': backupTargetJson(), 'existing': false});
      await tester.pumpAndSettle();
      expect(popped, isTrue);
    });
  });

  group('resultado', () {
    testWidgets(
      'destino com backup existente mostra um aviso e fecha com true',
      (tester) async {
        existing = true;
        await pumpScreen(tester);
        await choose(tester, 'Pasta/disco');
        await type(tester, 'Nome', 'USB');
        await type(tester, 'Pasta no servidor', '/mnt/usb');
        await fillPassword(tester);
        await submit(tester);
        expect(popped, isTrue);
        expect(
          find.text('Já havia um backup neste destino: 3 backups encontrados.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('sem backup existente não mostra o aviso', (tester) async {
      await pumpScreen(tester);
      await choose(tester, 'Pasta/disco');
      await type(tester, 'Nome', 'USB');
      await type(tester, 'Pasta no servidor', '/mnt/usb');
      await fillPassword(tester);
      await submit(tester);
      expect(find.textContaining('Já havia um backup'), findsNothing);
    });

    testWidgets('um erro do servidor aparece no ecrã e não fecha', (
      tester,
    ) async {
      api.responder = (_) async => throw _wrongPassword;
      await pumpScreen(tester);
      await choose(tester, 'Pasta/disco');
      await type(tester, 'Nome', 'USB');
      await type(tester, 'Pasta no servidor', '/mnt/usb');
      await fillPassword(tester);
      await submit(tester);
      expect(find.text('A password não é a deste backup'), findsOneWidget);
      expect(find.byType(AddServerBackupScreen), findsOneWidget);
      expect(popped, isNull);
      // o botão volta a estar ativo para tentar outra vez
      expect(find.text('Ligar e guardar'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull,
      );
    });

    testWidgets('o erro desaparece ao tentar outra vez com sucesso', (
      tester,
    ) async {
      api.responder = (_) async => throw _wrongPassword;
      await pumpScreen(tester);
      await choose(tester, 'Pasta/disco');
      await type(tester, 'Nome', 'USB');
      await type(tester, 'Pasta no servidor', '/mnt/usb');
      await fillPassword(tester);
      await submit(tester);
      api.responder = (_) async => {
        'target': backupTargetJson(),
        'existing': false,
      };
      await submit(tester);
      expect(popped, isTrue);
      expect(find.text('A password não é a deste backup'), findsNothing);
    });
  });
}
