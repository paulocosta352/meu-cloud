import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_cloud/core/api/api_exception.dart';
import 'package:meu_cloud/features/auth/account_export.dart';

import '../../helpers/fake_api_client.dart';
import '../../helpers/fake_file_picker.dart';

// O ramo web (`kIsWeb`: POST /auth/export-link + descarga no browser) não corre na
// VM de testes; precisa de um teste de browser. Aqui testa-se o ramo de telemóvel/
// desktop: ZIP descarregado para uma pasta temporária e entregue ao "Guardar como".
void main() {
  late FakeApiClient api;
  late FakeFilePicker picker;
  final originalPicker = FilePickerPlatform.instance;

  setUp(() {
    api = FakeApiClient();
    picker = FakeFilePicker();
    FilePickerPlatform.instance = picker;
  });
  tearDown(() => FilePickerPlatform.instance = originalPicker);

  Future<void> pumpAndExport(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => exportAccount(context, api),
              child: const Text('exportar'),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await tester.tap(find.text('exportar'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
  }

  /// O aviso "a preparar" está à frente na fila (e o seu temporizador corre em
  /// tempo real, por ter nascido dentro de `runAsync`): fecha-o à mão para ver o seguinte.
  Future<void> waitNextSnackBar(WidgetTester tester) async {
    ScaffoldMessenger.of(tester.element(find.byType(Scaffold)))
        .hideCurrentSnackBar();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('descarrega /auth/export e entrega o ZIP ao "Guardar como"', (
    tester,
  ) async {
    api.downloadBytes = [9, 8, 7, 6];
    await pumpAndExport(tester);
    final r = api.requests.single;
    expect(r.method, 'DOWNLOAD');
    expect(r.path, '/auth/export');
    expect(picker.saveCalls, 1);
    expect(picker.savedFileName, 'meu-cloud-export.zip');
    expect(picker.savedMimeType, 'application/zip');
    expect(picker.savedBytes, [9, 8, 7, 6]);
  });

  testWidgets('avisa que está a preparar a exportação', (tester) async {
    await pumpAndExport(tester);
    expect(find.text('A preparar a exportação… pode demorar.'), findsOneWidget);
  });

  testWidgets('apaga a pasta temporária no fim', (tester) async {
    await pumpAndExport(tester);
    final savePath = api.requests.single.data! as String;
    expect(File(savePath).existsSync(), isFalse);
    expect(Directory(File(savePath).parent.path).existsSync(), isFalse);
  });

  testWidgets('erro da API na descarga mostra a mensagem e não guarda nada', (
    tester,
  ) async {
    api.responder = (_) async =>
        throw const ApiException(code: 'X', message: 'Exportação indisponível');
    await pumpAndExport(tester);
    await waitNextSnackBar(tester);
    expect(find.text('Exportação indisponível'), findsOneWidget);
    expect(picker.saveCalls, 0);
  });

  testWidgets('erro de rede mostra a frase de rede', (tester) async {
    api.responder = (_) async => throw ApiException.network();
    await pumpAndExport(tester);
    await waitNextSnackBar(tester);
    expect(find.text(ApiException.network().message), findsOneWidget);
    expect(picker.saveCalls, 0);
  });

  testWidgets('limpa a pasta temporária mesmo quando a descarga falha', (
    tester,
  ) async {
    api.responder = (_) async =>
        throw const ApiException(code: 'X', message: 'falhou');
    await pumpAndExport(tester);
    final savePath = api.requests.single.data! as String;
    expect(Directory(File(savePath).parent.path).existsSync(), isFalse);
  });

  // Não coberto: o limite de 300 MB (`accountExportTooBig`) exigiria um ficheiro
  // temporário de >300 MB (o limite é uma constante privada); fica por testar.
}
