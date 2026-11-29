import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/vault/vault_crypto.dart';
import 'package:meu_cloud/features/vault/vault_repository.dart';
import 'package:meu_cloud/features/vault/vault_screen.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_vault_server.dart';

/// Ficheiro escolhido com o conteúdo em memória (sem tocar no disco).
final class _MemoryFile extends PlatformFile {
  _MemoryFile(this.name, String text)
    : _data = Uint8List.fromList(utf8.encode(text));

  @override
  final String name;
  final Uint8List _data;

  @override
  XFile get xFile => XFile.fromData(_data, name: name);

  @override
  Uri get uri => Uri.parse('memory://$name');

  @override
  int? lengthSync() => _data.length;

  @override
  Future<int?> length() async => _data.length;

  @override
  Future<Uint8List> readAsBytes() async => _data;

  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(_data);
}

const _password = 'password-do-cofre';

void main() {
  late FakeApiClient api;
  late FakeVaultServer server;
  late VaultRepository repo;
  late List<PlatformFile> picked;
  late List<(String, List<int>)> saved;
  final crypto = VaultCrypto(iterations: 10, chunkSize: 16);

  setUp(() {
    api = FakeApiClient();
    server = FakeVaultServer(api);
    repo = VaultRepository(api, crypto: crypto);
    picked = [];
    saved = [];
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: VaultScreen(
          vault: repo,
          pickFiles: () async => picked,
          saveFile: (name, bytes) async => saved.add((name, bytes)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Cria um cofre já com ficheiros (noutro "dispositivo"); o do ecrã começa fechado.
  Future<void> seed(
    WidgetTester tester, {
    Map<String, String> files = const {},
  }) => tester.runAsync(() async {
    final other = VaultRepository(api, crypto: crypto);
    await other.create(_password);
    for (final e in files.entries) {
      await other.add(e.key, Uint8List.fromList(utf8.encode(e.value)));
    }
  });

  Future<void> typePassword(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField).first, text);
  }

  /// Toca num botão e espera pelo trabalho de criptografia (que corre fora do relógio falso).
  Future<void> tapAndWork(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
  }

  group('carregar', () {
    testWidgets('mostra um indicador enquanto pede o estado ao servidor', (
      tester,
    ) async {
      final completer = Completer<Map<String, dynamic>>();
      api.responder = (_) => completer.future;
      await tester.pumpWidget(MaterialApp(home: VaultScreen(vault: repo)));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      completer.complete({'vault': null});
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('se o servidor falhar mostra a mensagem de erro', (
      tester,
    ) async {
      server.failWith = const ApiException(
        code: 'X',
        message: 'Servidor em baixo',
        statusCode: 500,
      );
      await pumpScreen(tester);
      expect(find.text('Servidor em baixo'), findsOneWidget);
    });
  });

  group('criar o cofre', () {
    testWidgets(
      'sem cofre mostra o formulário de criação com o aviso de não recuperação',
      (tester) async {
        await pumpScreen(tester);
        expect(
          find.textContaining('guarda ficheiros encriptados'),
          findsOneWidget,
        );
        expect(find.textContaining('ninguém consegue abrir'), findsOneWidget);
        expect(find.text('Criar o cofre'), findsOneWidget);
        expect(find.byType(TextField), findsNWidgets(2));
        expect(find.text('Esqueci a password do cofre'), findsNothing);
      },
    );

    testWidgets('uma password curta mostra erro e não cria nada', (
      tester,
    ) async {
      await pumpScreen(tester);
      await tester.enterText(find.byType(TextField).at(0), 'curta');
      await tester.enterText(find.byType(TextField).at(1), 'curta');
      await tester.tap(find.text('Criar o cofre'));
      await tester.pumpAndSettle();
      expect(find.text('Pelo menos 8 caracteres'), findsOneWidget);
      expect(server.meta, isNull);
    });

    testWidgets('passwords diferentes mostram erro e não criam nada', (
      tester,
    ) async {
      await pumpScreen(tester);
      await tester.enterText(find.byType(TextField).at(0), 'password-um-1');
      await tester.enterText(find.byType(TextField).at(1), 'password-dois-2');
      await tester.tap(find.text('Criar o cofre'));
      await tester.pumpAndSettle();
      expect(find.text('As passwords não coincidem'), findsOneWidget);
      expect(server.meta, isNull);
    });

    testWidgets('com passwords iguais cria o cofre e mostra-o aberto e vazio', (
      tester,
    ) async {
      await pumpScreen(tester);
      await tester.enterText(find.byType(TextField).at(0), _password);
      await tester.enterText(find.byType(TextField).at(1), _password);
      await tapAndWork(tester, find.text('Criar o cofre'));
      expect(server.meta, isNotNull);
      expect(find.text('O cofre está vazio.'), findsOneWidget);
      expect(find.text('Juntar ficheiros'), findsOneWidget);
      expect(find.byTooltip('Fechar o cofre'), findsOneWidget);
    });

    testWidgets(
      'se o servidor recusar mostra o erro e continua no formulário',
      (tester) async {
        await pumpScreen(tester);
        server.failWith = const ApiException(
          code: 'X',
          message: 'Não foi possível criar',
          statusCode: 500,
        );
        await tester.enterText(find.byType(TextField).at(0), _password);
        await tester.enterText(find.byType(TextField).at(1), _password);
        await tapAndWork(tester, find.text('Criar o cofre'));
        expect(find.text('Não foi possível criar'), findsOneWidget);
        expect(find.text('Criar o cofre'), findsOneWidget);
      },
    );
  });

  group('abrir o cofre', () {
    testWidgets(
      'com cofre mostra o formulário para abrir, sem repetir a password',
      (tester) async {
        await seed(tester);
        await pumpScreen(tester);
        expect(find.text('Abrir'), findsOneWidget);
        expect(find.byType(TextField), findsOneWidget);
        expect(find.text('Não tenho a chave: apagar o cofre'), findsOneWidget);
        expect(find.textContaining('ninguém consegue abrir'), findsNothing);
      },
    );

    testWidgets('com a password errada mostra o erro e continua fechado', (
      tester,
    ) async {
      await seed(tester);
      await pumpScreen(tester);
      await typePassword(tester, 'password-errada');
      await tapAndWork(tester, find.text('Abrir'));
      expect(find.text('Password do cofre errada'), findsOneWidget);
      expect(repo.isOpen, isFalse);
      expect(find.text('Juntar ficheiros'), findsNothing);
    });

    testWidgets('com a password certa mostra a lista de ficheiros', (
      tester,
    ) async {
      await seed(
        tester,
        files: {'ferias.txt': 'sol', 'contrato.txt': 'assinado'},
      );
      await pumpScreen(tester);
      await typePassword(tester, _password);
      await tapAndWork(tester, find.text('Abrir'));
      expect(repo.isOpen, isTrue);
      expect(find.text('ferias.txt'), findsOneWidget);
      expect(find.text('contrato.txt'), findsOneWidget);
      expect(find.text('3 B'), findsOneWidget);
      expect(find.text('O cofre está vazio.'), findsNothing);
    });

    testWidgets('um index estragado mostra o aviso de ficheiro estragado', (
      tester,
    ) async {
      await seed(tester, files: {'a.txt': 'x'});
      server.blobs['index'] = Uint8List.fromList(server.blobs['index']!)
        ..[20] ^= 0xff;
      await pumpScreen(tester);
      await typePassword(tester, _password);
      await tapAndWork(tester, find.text('Abrir'));
      expect(find.textContaining('estragado ou foi alterado'), findsOneWidget);
    });
  });

  group('cofre aberto', () {
    Future<void> openVault(
      WidgetTester tester, {
      Map<String, String> files = const {},
    }) async {
      await seed(tester, files: files);
      await pumpScreen(tester);
      await typePassword(tester, _password);
      await tapAndWork(tester, find.text('Abrir'));
    }

    testWidgets('juntar ficheiros encripta, envia e mostra-os na lista', (
      tester,
    ) async {
      await openVault(tester);
      picked = [
        _MemoryFile('nota.txt', 'olá cofre'),
        _MemoryFile('b.txt', 'bbb'),
      ];
      await tapAndWork(tester, find.text('Juntar ficheiros'));
      expect(find.text('nota.txt'), findsOneWidget);
      expect(find.text('b.txt'), findsOneWidget);
      expect(find.text('O cofre está vazio.'), findsNothing);
      // index + 2 ficheiros
      expect(server.blobs, hasLength(3));
      for (final blob in server.blobs.values) {
        expect(
          utf8.decode(blob, allowMalformed: true),
          isNot(contains('olá cofre')),
        );
      }
    });

    testWidgets('se não escolher nenhum ficheiro não faz nada', (tester) async {
      await openVault(tester);
      final before = api.requests.length;
      picked = [];
      await tapAndWork(tester, find.text('Juntar ficheiros'));
      expect(api.requests.length, before);
      expect(find.text('O cofre está vazio.'), findsOneWidget);
    });

    testWidgets('se o servidor recusar o envio mostra o erro', (tester) async {
      await openVault(tester);
      server.failWith = const ApiException(
        code: 'FILE_TOO_LARGE',
        message: 'Ficheiro demasiado grande',
        statusCode: 413,
      );
      picked = [_MemoryFile('nota.txt', 'x')];
      await tapAndWork(tester, find.text('Juntar ficheiros'));
      expect(find.text('Ficheiro demasiado grande'), findsOneWidget);
      expect(find.text('nota.txt'), findsNothing);
    });

    testWidgets('guardar desencripta e entrega nome e conteúdo originais', (
      tester,
    ) async {
      await openVault(tester, files: {'nota.txt': 'conteúdo secreto'});
      await tapAndWork(tester, find.byTooltip('Descarregar'));
      expect(saved, hasLength(1));
      expect(saved.single.$1, 'nota.txt');
      expect(utf8.decode(saved.single.$2), 'conteúdo secreto');
    });

    testWidgets('tocar no ficheiro também o guarda', (tester) async {
      await openVault(tester, files: {'nota.txt': 'abc'});
      await tapAndWork(tester, find.text('nota.txt'));
      expect(saved.single.$1, 'nota.txt');
    });

    testWidgets(
      'um bloco alterado no servidor mostra o aviso e não guarda nada',
      (tester) async {
        await openVault(tester, files: {'nota.txt': 'abc'});
        final id = server.blobs.keys.firstWhere((k) => k != 'index');
        server.blobs[id] = Uint8List.fromList(server.blobs[id]!)..[20] ^= 0x01;
        await tapAndWork(tester, find.byTooltip('Descarregar'));
        expect(
          find.textContaining('estragado ou foi alterado'),
          findsOneWidget,
        );
        expect(saved, isEmpty);
      },
    );

    testWidgets('apagar pede confirmação e só apaga ao confirmar', (
      tester,
    ) async {
      await openVault(tester, files: {'nota.txt': 'abc', 'outra.txt': 'def'});
      await tester.tap(find.byTooltip('Apagar').first);
      await tester.pumpAndSettle();
      expect(find.text('Apagar "nota.txt" do cofre?'), findsOneWidget);
      expect(find.textContaining('não usa o Lixo'), findsOneWidget);
      await tapAndWork(tester, find.widgetWithText(FilledButton, 'Apagar'));
      expect(find.text('nota.txt'), findsNothing);
      expect(find.text('outra.txt'), findsOneWidget);
      expect(server.blobs, hasLength(2)); // index + outra.txt
    });

    testWidgets('cancelar a confirmação mantém o ficheiro', (tester) async {
      await openVault(tester, files: {'nota.txt': 'abc'});
      await tester.tap(find.byTooltip('Apagar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(find.text('nota.txt'), findsOneWidget);
      expect(server.blobs, hasLength(2));
    });

    testWidgets('fechar o cofre volta ao formulário e limpa a chave', (
      tester,
    ) async {
      await openVault(tester, files: {'nota.txt': 'abc'});
      await tester.tap(find.byTooltip('Fechar o cofre'));
      await tester.pumpAndSettle();
      expect(repo.isOpen, isFalse);
      expect(find.text('nota.txt'), findsNothing);
      expect(find.text('Abrir'), findsOneWidget);
      expect(find.text('Juntar ficheiros'), findsNothing);
    });
  });

  group('esqueci a password', () {
    testWidgets('pede confirmação, apaga o cofre e passa a criar um novo', (
      tester,
    ) async {
      await seed(tester, files: {'a.txt': 'x'});
      await pumpScreen(tester);
      await tester.tap(find.text('Não tenho a chave: apagar o cofre'));
      await tester.pumpAndSettle();
      expect(find.text('Apagar o cofre todo?'), findsOneWidget);
      await tapAndWork(
        tester,
        find.widgetWithText(FilledButton, 'Apagar o cofre'),
      );
      expect(server.meta, isNull);
      expect(server.blobs, isEmpty);
      expect(find.text('Criar o cofre'), findsOneWidget);
    });

    testWidgets('cancelar não apaga nada', (tester) async {
      await seed(tester, files: {'a.txt': 'x'});
      await pumpScreen(tester);
      await tester.tap(find.text('Não tenho a chave: apagar o cofre'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(server.meta, isNotNull);
      expect(server.blobs, hasLength(2));
      expect(find.text('Abrir'), findsOneWidget);
    });
  });

  testWidgets('ao sair do ecrã o cofre fecha-se sozinho', (tester) async {
    await seed(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => VaultScreen(vault: repo),
                ),
              ),
              child: const Text('ir para o cofre'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ir para o cofre'));
    await tester.pumpAndSettle();
    await typePassword(tester, _password);
    await tapAndWork(tester, find.text('Abrir'));
    expect(repo.isOpen, isTrue);

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pop();
    await tester.pumpAndSettle();
    expect(repo.isOpen, isFalse);
  });
}
