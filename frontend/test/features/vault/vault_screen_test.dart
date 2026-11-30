import 'package:flutter/services.dart';

import 'dart:async';
import 'dart:convert';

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
  _MemoryFile(this.name, String text, {this.chunk})
    : _data = Uint8List.fromList(utf8.encode(text));

  /// Se indicado, o conteúdo é lido em pedaços deste tamanho (como um ficheiro grande).
  final int? chunk;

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
  Stream<Uint8List> readAsByteStream() {
    final size = chunk;
    if (size == null) return Stream.value(_data);
    return Stream.fromIterable([
      for (var i = 0; i < _data.length; i += size)
        _data.sublist(i, i + size > _data.length ? _data.length : i + size),
    ]);
  }
}

/// XFile que diz ter mais do que o máximo do cofre (sem ocupar memória).
class _HugeXFile extends XFile {
  _HugeXFile(String name) : super.fromData(Uint8List(0), name: name);

  @override
  Future<int> length() async => vaultMaxFileBytes + 1;
}

/// Ficheiro escolhido que ultrapassa o máximo do cofre.
final class _HugeFile extends PlatformFile {
  _HugeFile(this.name);

  @override
  final String name;

  @override
  XFile get xFile => _HugeXFile(name);

  @override
  Uri get uri => Uri.parse('memory://$name');

  @override
  int? lengthSync() => vaultMaxFileBytes + 1;

  @override
  Future<int?> length() async => vaultMaxFileBytes + 1;

  @override
  Future<Uint8List> readAsBytes() =>
      throw StateError('não devia ler um ficheiro grande demais');

  @override
  Stream<Uint8List> readAsByteStream() =>
      throw StateError('não devia ler um ficheiro grande demais');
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

  // ------------------------------------------------------------------ recuperação

  final recoveryFormat = RegExp(r'^([A-HJ-NP-Z2-9]{4}-){7}[A-HJ-NP-Z2-9]{4}$');

  /// Cria o cofre noutro "dispositivo" e devolve a chave de recuperação.
  Future<String> seedWithKey(
    WidgetTester tester, {
    Map<String, String> files = const {},
  }) async {
    final key = await tester.runAsync(() async {
      final other = VaultRepository(api, crypto: crypto);
      final recovery = await other.create(_password);
      for (final e in files.entries) {
        await other.add(e.key, Uint8List.fromList(utf8.encode(e.value)));
      }
      return recovery;
    });
    return key!;
  }

  /// Cofre criado antes de existir a chave de recuperação.
  Future<void> seedOld(WidgetTester tester) => tester.runAsync(() async {
    final (meta, key) = await crypto.create(_password);
    server.meta = meta.toJson();
    server.blobs['index'] = await crypto.encryptJson(<Object>[], key);
  });

  Future<void> unlockWith(WidgetTester tester, String password) async {
    await typePassword(tester, password);
    await tapAndWork(tester, find.text('Abrir'));
  }

  Finder inDialog(Finder f) =>
      find.descendant(of: find.byType(AlertDialog), matching: f);

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
  }

  /// Marca "Guardei a chave" e fecha o diálogo da chave de recuperação.
  Future<void> confirmRecoveryDialog(WidgetTester tester) async {
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'OK'));
    await tester.pumpAndSettle();
  }

  /// A chave de recuperação mostrada no diálogo.
  String shownRecovery(WidgetTester tester) =>
      tester.widget<SelectableText>(find.byType(SelectableText)).data!;

  group('chave de recuperação ao criar o cofre', () {
    Future<void> createVault(WidgetTester tester) async {
      await pumpScreen(tester);
      await tester.enterText(find.byType(TextField).at(0), _password);
      await tester.enterText(find.byType(TextField).at(1), _password);
      await tapAndWork(tester, find.text('Criar o cofre'));
    }

    testWidgets(
      'mostra a chave num diálogo, com o aviso de que só aparece agora',
      (tester) async {
        await createVault(tester);
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(find.text('Chave de recuperação'), findsOneWidget);
        expect(
          find.textContaining('É a única vez que aparece'),
          findsOneWidget,
        );
        expect(recoveryFormat.hasMatch(shownRecovery(tester)), isTrue);
        expect(find.text('Copiar'), findsOneWidget);
      },
    );

    testWidgets(
      'o botão OK está desativado até confirmar que guardou a chave',
      (tester) async {
        await createVault(tester);
        FilledButton ok() => tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'OK'),
        );
        expect(ok().onPressed, isNull);
        await tester.tap(find.byType(CheckboxListTile));
        await tester.pumpAndSettle();
        expect(ok().onPressed, isNotNull);
        // Desmarcar volta a bloquear.
        await tester.tap(find.byType(CheckboxListTile));
        await tester.pumpAndSettle();
        expect(ok().onPressed, isNull);
      },
    );

    testWidgets('tocar fora do diálogo não o fecha', (tester) async {
      await createVault(tester);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('a tecla Escape não fecha o diálogo', (tester) async {
      await createVault(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('o botão "voltar" não fecha o diálogo antes da confirmação', (
      tester,
    ) async {
      await createVault(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('depois de confirmar o diálogo fecha e o cofre fica à vista', (
      tester,
    ) async {
      await createVault(tester);
      await confirmRecoveryDialog(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('O cofre está vazio.'), findsOneWidget);
      expect(repo.isOpen, isTrue);
    });

    testWidgets('a chave mostrada abre mesmo o cofre guardado no servidor', (
      tester,
    ) async {
      await createVault(tester);
      final shown = shownRecovery(tester);
      final meta = VaultMetaData.fromJson(server.meta!);
      final key = await tester.runAsync(
        () => crypto.unlockWithRecovery(shown, meta),
      );
      expect(await key!.extractBytes(), hasLength(32));
    });

    testWidgets('"Copiar" põe a chave na área de transferência', (
      tester,
    ) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await createVault(tester);
      await tester.tap(find.text('Copiar'));
      await tester.pumpAndSettle();
      expect(copied, shownRecovery(tester));
      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('se a criação falhar não mostra nenhuma chave', (tester) async {
      await pumpScreen(tester);
      server.failWith = const ApiException(
        code: 'X',
        message: 'Não foi possível criar',
        statusCode: 500,
      );
      await tester.enterText(find.byType(TextField).at(0), _password);
      await tester.enterText(find.byType(TextField).at(1), _password);
      await tapAndWork(tester, find.text('Criar o cofre'));
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  group('menu do cofre aberto', () {
    testWidgets('fechado (formulário) não há menu', (tester) async {
      await seedWithKey(tester);
      await pumpScreen(tester);
      expect(find.byType(PopupMenuButton<String>), findsNothing);
    });

    testWidgets(
      'aberto mostra "Mudar a password" e "Nova chave de recuperação"',
      (tester) async {
        await seedWithKey(tester);
        await pumpScreen(tester);
        await unlockWith(tester, _password);
        await openMenu(tester);
        expect(find.text('Mudar a password'), findsOneWidget);
        expect(find.text('Nova chave de recuperação'), findsOneWidget);
        expect(find.text('Criar chave de recuperação'), findsNothing);
      },
    );

    testWidgets('um cofre antigo mostra "Criar chave de recuperação"', (
      tester,
    ) async {
      await seedOld(tester);
      await pumpScreen(tester);
      await unlockWith(tester, _password);
      await openMenu(tester);
      expect(find.text('Criar chave de recuperação'), findsOneWidget);
      expect(find.text('Nova chave de recuperação'), findsNothing);
    });

    group('nova chave de recuperação', () {
      testWidgets('pede confirmação e cancelar não muda nada', (tester) async {
        await seedWithKey(tester);
        await pumpScreen(tester);
        await unlockWith(tester, _password);
        final before = jsonEncode(server.meta);
        await openMenu(tester);
        await tester.tap(find.text('Nova chave de recuperação'));
        await tester.pumpAndSettle();
        expect(
          find.text(
            'A chave de recuperação anterior deixa de servir. Continuar?',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Cancelar'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(jsonEncode(server.meta), before);
      });

      testWidgets(
        'confirmar mostra a chave nova e a anterior deixa de servir',
        (tester) async {
          final old = await seedWithKey(tester);
          await pumpScreen(tester);
          await unlockWith(tester, _password);
          await openMenu(tester);
          await tester.tap(find.text('Nova chave de recuperação'));
          await tester.pumpAndSettle();
          await tapAndWork(
            tester,
            find.widgetWithText(FilledButton, 'Nova chave de recuperação'),
          );
          expect(find.text('Chave de recuperação'), findsOneWidget);
          final fresh = shownRecovery(tester);
          expect(recoveryFormat.hasMatch(fresh), isTrue);
          expect(fresh, isNot(old));

          final meta = VaultMetaData.fromJson(server.meta!);
          await tester.runAsync(() async {
            await expectLater(
              crypto.unlockWithRecovery(old, meta),
              throwsA(isA<WrongVaultPassword>()),
            );
            await crypto.unlockWithRecovery(fresh, meta);
          });
          await confirmRecoveryDialog(tester);
          expect(find.byType(AlertDialog), findsNothing);
        },
      );

      testWidgets(
        'num cofre antigo mostra a chave logo, sem pedir confirmação',
        (tester) async {
          await seedOld(tester);
          await pumpScreen(tester);
          await unlockWith(tester, _password);
          await openMenu(tester);
          await tapAndWork(tester, find.text('Criar chave de recuperação'));
          expect(find.text('Continuar?'), findsNothing);
          expect(find.text('Chave de recuperação'), findsOneWidget);
          expect(recoveryFormat.hasMatch(shownRecovery(tester)), isTrue);
          expect(VaultMetaData.fromJson(server.meta!).hasRecovery, isTrue);
          await confirmRecoveryDialog(tester);

          // Agora o menu já oferece trocar a chave.
          await openMenu(tester);
          expect(find.text('Nova chave de recuperação'), findsOneWidget);
          expect(find.text('Criar chave de recuperação'), findsNothing);
        },
      );

      testWidgets('se o servidor falhar mostra o erro e nenhuma chave', (
        tester,
      ) async {
        await seedOld(tester);
        await pumpScreen(tester);
        await unlockWith(tester, _password);
        server.failWith = const ApiException(
          code: 'X',
          message: 'Servidor em baixo',
          statusCode: 500,
        );
        await openMenu(tester);
        await tapAndWork(tester, find.text('Criar chave de recuperação'));
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('Servidor em baixo'), findsOneWidget);
      });
    });

    group('mudar a password', () {
      Future<void> openChangeDialog(WidgetTester tester) async {
        await seedWithKey(tester, files: {'a.txt': 'x'});
        await pumpScreen(tester);
        await unlockWith(tester, _password);
        await openMenu(tester);
        await tester.tap(find.text('Mudar a password'));
        await tester.pumpAndSettle();
      }

      testWidgets('abre um diálogo com a password nova e a repetição', (
        tester,
      ) async {
        await openChangeDialog(tester);
        expect(inDialog(find.byType(TextField)), findsNWidgets(2));
        expect(find.text('Password nova do cofre'), findsOneWidget);
        expect(find.text('Repetir nova password'), findsOneWidget);
      });

      testWidgets('uma password curta mostra erro e o diálogo continua', (
        tester,
      ) async {
        await openChangeDialog(tester);
        final before = jsonEncode(server.meta);
        await tester.enterText(inDialog(find.byType(TextField)).at(0), 'curta');
        await tester.enterText(inDialog(find.byType(TextField)).at(1), 'curta');
        await tester.tap(find.text('Guardar'));
        await tester.pumpAndSettle();
        expect(find.text('Pelo menos 8 caracteres'), findsOneWidget);
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(jsonEncode(server.meta), before);
      });

      testWidgets('passwords diferentes mostram erro e o diálogo continua', (
        tester,
      ) async {
        await openChangeDialog(tester);
        final before = jsonEncode(server.meta);
        await tester.enterText(
          inDialog(find.byType(TextField)).at(0),
          'password-nova-1',
        );
        await tester.enterText(
          inDialog(find.byType(TextField)).at(1),
          'password-nova-2',
        );
        await tester.tap(find.text('Guardar'));
        await tester.pumpAndSettle();
        expect(find.text('As passwords não coincidem'), findsOneWidget);
        expect(jsonEncode(server.meta), before);
      });

      testWidgets('cancelar não muda a password', (tester) async {
        await openChangeDialog(tester);
        final before = jsonEncode(server.meta);
        await tester.tap(find.text('Cancelar'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(jsonEncode(server.meta), before);
      });

      testWidgets('com passwords iguais grava, avisa e a nova abre o cofre', (
        tester,
      ) async {
        await openChangeDialog(tester);
        await tester.enterText(
          inDialog(find.byType(TextField)).at(0),
          'password-nova-1',
        );
        await tester.enterText(
          inDialog(find.byType(TextField)).at(1),
          'password-nova-1',
        );
        await tapAndWork(tester, find.text('Guardar'));
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('Password do cofre mudada.'), findsOneWidget);
        // O cofre continua aberto e com os mesmos ficheiros.
        expect(find.text('a.txt'), findsOneWidget);

        final meta = VaultMetaData.fromJson(server.meta!);
        await tester.runAsync(() async {
          await crypto.unlock('password-nova-1', meta);
          await expectLater(
            crypto.unlock(_password, meta),
            throwsA(isA<WrongVaultPassword>()),
          );
        });
      });
    });
  });

  group('esqueci-me da password: usar a chave de recuperação', () {
    testWidgets(
      'com recuperação mostra "usar a chave" e "apagar", sem "Esqueci a password"',
      (tester) async {
        await seedWithKey(tester);
        await pumpScreen(tester);
        expect(
          find.text('Esqueci-me da password: usar a chave de recuperação'),
          findsOneWidget,
        );
        expect(find.text('Não tenho a chave: apagar o cofre'), findsOneWidget);
        expect(find.text('Esqueci a password do cofre'), findsNothing);
      },
    );

    testWidgets('um cofre antigo só mostra "Esqueci a password do cofre"', (
      tester,
    ) async {
      await seedOld(tester);
      await pumpScreen(tester);
      expect(find.text('Esqueci a password do cofre'), findsOneWidget);
      expect(
        find.text('Esqueci-me da password: usar a chave de recuperação'),
        findsNothing,
      );
      expect(find.text('Não tenho a chave: apagar o cofre'), findsNothing);
    });

    testWidgets(
      'num cofre antigo "Esqueci a password" apaga o cofre depois de confirmar',
      (tester) async {
        await seedOld(tester);
        await pumpScreen(tester);
        await tester.tap(find.text('Esqueci a password do cofre'));
        await tester.pumpAndSettle();
        expect(find.text('Apagar o cofre todo?'), findsOneWidget);
        await tapAndWork(
          tester,
          find.widgetWithText(FilledButton, 'Apagar o cofre'),
        );
        expect(server.meta, isNull);
        expect(find.text('Criar o cofre'), findsOneWidget);
      },
    );

    group('diálogo "Recuperar o cofre"', () {
      late String recovery;

      Future<void> openRecoverDialog(WidgetTester tester) async {
        recovery = await seedWithKey(tester, files: {'a.txt': 'x'});
        await pumpScreen(tester);
        await tester.tap(
          find.text('Esqueci-me da password: usar a chave de recuperação'),
        );
        await tester.pumpAndSettle();
      }

      Future<void> fill(
        WidgetTester tester, {
        required String key,
        String password = 'password-nova-1',
        String? confirm,
      }) async {
        final fields = inDialog(find.byType(TextField));
        await tester.enterText(fields.at(0), key);
        await tester.enterText(fields.at(1), password);
        await tester.enterText(fields.at(2), confirm ?? password);
      }

      testWidgets('mostra os três campos', (tester) async {
        await openRecoverDialog(tester);
        expect(find.text('Recuperar o cofre'), findsOneWidget);
        expect(inDialog(find.byType(TextField)), findsNWidgets(3));
        expect(find.text('Recuperar'), findsOneWidget);
      });

      testWidgets('com a chave certa abre o cofre com a password nova', (
        tester,
      ) async {
        await openRecoverDialog(tester);
        await fill(tester, key: recovery);
        await tapAndWork(tester, find.text('Recuperar'));
        expect(find.byType(AlertDialog), findsNothing);
        expect(repo.isOpen, isTrue);
        expect(find.text('a.txt'), findsOneWidget);
        expect(find.text('Juntar ficheiros'), findsOneWidget);

        final meta = VaultMetaData.fromJson(server.meta!);
        await tester.runAsync(() async {
          await crypto.unlock('password-nova-1', meta);
        });
      });

      testWidgets('aceita a chave em minúsculas e com espaços', (tester) async {
        await openRecoverDialog(tester);
        await fill(
          tester,
          key: ' ${recovery.toLowerCase().replaceAll('-', ' ')} ',
        );
        await tapAndWork(tester, find.text('Recuperar'));
        expect(repo.isOpen, isTrue);
      });

      testWidgets('uma chave errada mostra o erro e o diálogo continua', (
        tester,
      ) async {
        await openRecoverDialog(tester);
        final before = jsonEncode(server.meta);
        await fill(tester, key: VaultCrypto.formatRecovery(List.filled(20, 4)));
        await tapAndWork(tester, find.text('Recuperar'));
        expect(
          find.text('Essa chave de recuperação não abre este cofre.'),
          findsOneWidget,
        );
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(repo.isOpen, isFalse);
        expect(jsonEncode(server.meta), before);
      });

      testWidgets('uma chave vazia mostra o mesmo erro', (tester) async {
        await openRecoverDialog(tester);
        await fill(tester, key: '');
        await tapAndWork(tester, find.text('Recuperar'));
        expect(
          find.text('Essa chave de recuperação não abre este cofre.'),
          findsOneWidget,
        );
      });

      testWidgets('uma password curta mostra erro e não tenta recuperar', (
        tester,
      ) async {
        await openRecoverDialog(tester);
        api.requests.clear();
        await fill(tester, key: recovery, password: 'curta');
        await tester.tap(find.text('Recuperar'));
        await tester.pumpAndSettle();
        expect(find.text('Pelo menos 8 caracteres'), findsOneWidget);
        expect(api.requests, isEmpty);
      });

      testWidgets('passwords diferentes mostram erro e não tentam recuperar', (
        tester,
      ) async {
        await openRecoverDialog(tester);
        api.requests.clear();
        await fill(tester, key: recovery, confirm: 'password-nova-2');
        await tester.tap(find.text('Recuperar'));
        await tester.pumpAndSettle();
        expect(find.text('As passwords não coincidem'), findsOneWidget);
        expect(api.requests, isEmpty);
      });

      testWidgets('se o servidor falhar mostra a mensagem e não abre', (
        tester,
      ) async {
        await openRecoverDialog(tester);
        await fill(tester, key: recovery);
        server.failWith = const ApiException(
          code: 'X',
          message: 'Servidor em baixo',
          statusCode: 500,
        );
        await tapAndWork(tester, find.text('Recuperar'));
        expect(find.text('Servidor em baixo'), findsOneWidget);
        expect(repo.isOpen, isFalse);
      });

      testWidgets('cancelar fecha o diálogo e o cofre continua fechado', (
        tester,
      ) async {
        await openRecoverDialog(tester);
        await tester.tap(find.text('Cancelar'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(repo.isOpen, isFalse);
        expect(find.text('Abrir'), findsOneWidget);
      });
    });
  });

  // ------------------------------------------------------- cofre grande (stream)

  group('vaultCanPreview', () {
    test('aceita fotos', () {
      for (final name in [
        'a.jpg',
        'a.jpeg',
        'a.png',
        'a.gif',
        'a.webp',
        'a.bmp',
      ]) {
        expect(vaultCanPreview(name), isTrue, reason: name);
      }
    });

    test('aceita texto', () {
      for (final name in [
        'a.txt',
        'a.md',
        'a.csv',
        'a.json',
        'a.log',
        'a.xml',
      ]) {
        expect(vaultCanPreview(name), isTrue, reason: name);
      }
    });

    test('ignora maiúsculas na extensão', () {
      expect(vaultCanPreview('FOTO.JPG'), isTrue);
      expect(vaultCanPreview('Notas.TxT'), isTrue);
    });

    test('usa só a última extensão', () {
      expect(vaultCanPreview('relatorio.final.png'), isTrue);
      expect(vaultCanPreview('foto.png.zip'), isFalse);
    });

    test('recusa o que não é foto nem texto', () {
      for (final name in ['a.pdf', 'a.mp4', 'a.zip', 'a.docx', 'a.svg']) {
        expect(vaultCanPreview(name), isFalse, reason: name);
      }
    });

    test('recusa nomes sem extensão ou só com o nome da extensão', () {
      expect(vaultCanPreview('README'), isFalse);
      expect(vaultCanPreview('txt'), isFalse);
      expect(vaultCanPreview('png'), isFalse);
      expect(vaultCanPreview(''), isFalse);
      expect(vaultCanPreview('ficheiro.'), isFalse);
    });
  });

  test('os limites do cofre são 4 GB por ficheiro e 50 MB para ver', () {
    expect(vaultMaxFileBytes, 4 * 1024 * 1024 * 1024);
    expect(vaultMaxPreviewBytes, 50 * 1024 * 1024);
  });

  group('juntar ficheiros (em stream)', () {
    Future<void> openEmpty(WidgetTester tester) async {
      await seed(tester);
      await pumpScreen(tester);
      await unlockWith(tester, _password);
    }

    testWidgets(
      'um ficheiro lido aos bocados fica encriptado e inteiro no servidor',
      (tester) async {
        await openEmpty(tester);
        const text =
            'um conteúdo que ocupa vários bocados do cofre, bem mais de 16 bytes';
        picked = [_MemoryFile('grande.txt', text, chunk: 7)];
        await tapAndWork(tester, find.text('Juntar ficheiros'));
        expect(find.text('grande.txt'), findsOneWidget);

        final id = server.blobs.keys.firstWhere((k) => k != 'index');
        // O ficheiro enviado tem o tamanho previsto e o conteúdo certo.
        expect(
          server.blobs[id]!.length,
          crypto.encryptedLength(utf8.encode(text).length),
        );
        expect(
          utf8.decode(server.blobs[id]!, allowMalformed: true),
          isNot(contains('bocados')),
        );
        await tapAndWork(tester, find.byTooltip('Descarregar'));
        expect(utf8.decode(saved.single.$2), text);
      },
    );

    testWidgets('mostra o tamanho do ficheiro na lista', (tester) async {
      await openEmpty(tester);
      picked = [_MemoryFile('dez.txt', '1234567890', chunk: 4)];
      await tapAndWork(tester, find.text('Juntar ficheiros'));
      expect(find.text('10 B'), findsOneWidget);
    });

    testWidgets('um ficheiro vazio também se junta', (tester) async {
      await openEmpty(tester);
      picked = [_MemoryFile('vazio.txt', '')];
      await tapAndWork(tester, find.text('Juntar ficheiros'));
      expect(find.text('vazio.txt'), findsOneWidget);
      expect(find.text('0 B'), findsOneWidget);
    });

    testWidgets('envia cada ficheiro com PUT, depois a lista', (tester) async {
      await openEmpty(tester);
      api.requests.clear();
      picked = [_MemoryFile('a.txt', 'aaa'), _MemoryFile('b.txt', 'bbb')];
      await tapAndWork(tester, find.text('Juntar ficheiros'));
      final puts = api.requests.where((r) => r.method == 'PUT').toList();
      expect(puts, hasLength(4)); // (ficheiro + lista) x 2
      expect(puts.where((r) => r.path == '/vault/blobs/index'), hasLength(2));
    });

    testWidgets('um ficheiro acima de 4 GB é recusado com aviso e não é lido', (
      tester,
    ) async {
      await openEmpty(tester);
      api.requests.clear();
      picked = [_HugeFile('enorme.bin')];
      await tapAndWork(tester, find.text('Juntar ficheiros'));
      expect(find.textContaining('enorme.bin'), findsOneWidget);
      expect(api.requests.where((r) => r.method == 'PUT'), isEmpty);
      expect(find.text('O cofre está vazio.'), findsOneWidget);
    });

    testWidgets(
      'o aviso do ficheiro grande demais não fala dos 100 MB antigos',
      (tester) async {
        await openEmpty(tester);
        picked = [_HugeFile('enorme.bin')];
        await tapAndWork(tester, find.text('Juntar ficheiros'));
        // O máximo é 4 GB: o texto não pode continuar a dizer 100 MB.
        expect(find.textContaining('100 MB'), findsNothing);
      },
    );

    testWidgets('um ficheiro grande demais não impede os outros de entrar', (
      tester,
    ) async {
      await openEmpty(tester);
      picked = [_HugeFile('enorme.bin'), _MemoryFile('pequeno.txt', 'ok')];
      await tapAndWork(tester, find.text('Juntar ficheiros'));
      expect(find.text('pequeno.txt'), findsOneWidget);
      expect(find.text('enorme.bin'), findsNothing);
      expect(find.textContaining('enorme.bin'), findsOneWidget); // no aviso
    });
  });

  group('ver dentro da app', () {
    // PNG de 1x1 pixel.
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
    );

    Future<void> openWith(
      WidgetTester tester,
      Map<String, String> files,
    ) async {
      await seed(tester, files: files);
      await pumpScreen(tester);
      await unlockWith(tester, _password);
    }

    testWidgets('só os ficheiros de foto ou texto têm o botão "Ver"', (
      tester,
    ) async {
      await openWith(tester, {'nota.txt': 'x', 'contrato.pdf': 'y'});
      expect(find.byTooltip('Ver'), findsOneWidget);
      expect(find.byTooltip('Descarregar'), findsNWidgets(2));
    });

    testWidgets('um ficheiro de texto abre num diálogo com o conteúdo', (
      tester,
    ) async {
      await openWith(tester, {'nota.txt': 'olá, cofre secreto'});
      await tapAndWork(tester, find.byTooltip('Ver'));
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('olá, cofre secreto'), findsOneWidget);
      // Só se vê: nada é guardado.
      expect(saved, isEmpty);
    });

    testWidgets('o botão fechar volta à lista', (tester) async {
      await openWith(tester, {'nota.txt': 'abc'});
      await tapAndWork(tester, find.byTooltip('Ver'));
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('nota.txt'), findsOneWidget);
    });

    testWidgets('uma foto abre numa imagem ampliável', (tester) async {
      await tester.runAsync(() async {
        final other = VaultRepository(api, crypto: crypto);
        await other.create(_password);
        await other.add('foto.png', png);
      });
      await pumpScreen(tester);
      await unlockWith(tester, _password);
      await tapAndWork(tester, find.byTooltip('Ver'));
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
      expect(saved, isEmpty);
    });

    testWidgets('um ficheiro estragado mostra o aviso e não abre o diálogo', (
      tester,
    ) async {
      await openWith(tester, {'nota.txt': 'abc'});
      final id = server.blobs.keys.firstWhere((k) => k != 'index');
      server.blobs[id] = Uint8List.fromList(server.blobs[id]!)..[20] ^= 0x01;
      await tapAndWork(tester, find.byTooltip('Ver'));
      expect(find.byType(Dialog), findsNothing);
      expect(find.textContaining('estragado ou foi alterado'), findsOneWidget);
    });

    /// Põe na lista um ficheiro com o tamanho dado (sem ter os bytes: só conta o tamanho).
    Future<void> openWithSizedItem(WidgetTester tester, int size) async {
      await tester.runAsync(() async {
        final other = VaultRepository(api, crypto: crypto);
        await other.create(_password);
        final key = await crypto.unlock(
          _password,
          VaultMetaData.fromJson(server.meta!),
        );
        server.blobs['index'] = await crypto.encryptJson([
          {
            'id': 'grande',
            'name': 'grande.txt',
            'size': size,
            'addedAt': DateTime.utc(2026, 1, 1).toIso8601String(),
          },
        ], key);
      });
      await pumpScreen(tester);
      await unlockWith(tester, _password);
    }

    testWidgets('acima de 50 MB avisa para descarregar e não pede o ficheiro', (
      tester,
    ) async {
      await openWithSizedItem(tester, vaultMaxPreviewBytes + 1);
      api.bytesRequests.clear();
      await tapAndWork(tester, find.byTooltip('Ver'));
      expect(
        find.text('Este ficheiro é grande demais para ver aqui: descarrega-o.'),
        findsOneWidget,
      );
      expect(api.bytesRequests, isEmpty);
      expect(find.byType(Dialog), findsNothing);
    });

    testWidgets('com exatamente 50 MB já tenta abrir (o limite é inclusivo)', (
      tester,
    ) async {
      await openWithSizedItem(tester, vaultMaxPreviewBytes);
      api.bytesRequests.clear();
      await tapAndWork(tester, find.byTooltip('Ver'));
      expect(api.bytesRequests.single.path, '/vault/blobs/grande');
      expect(
        find.text('Este ficheiro é grande demais para ver aqui: descarrega-o.'),
        findsNothing,
      );
    });

    testWidgets('descarregar continua a funcionar acima de 50 MB', (
      tester,
    ) async {
      await openWithSizedItem(tester, vaultMaxPreviewBytes + 1);
      api.bytesRequests.clear();
      await tapAndWork(tester, find.byTooltip('Descarregar'));
      // Tentou descarregar (o bloco não existe neste teste, por isso dá 404).
      expect(api.bytesRequests.single.path, '/vault/blobs/grande');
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
