// Corre só no browser (não usa o Flutter, por isso usa o executor de testes do Dart):
//   dart test -p chrome test/core/platform/browser_files_web_test.dart
@TestOn('browser')
library;

import 'dart:convert';
import 'dart:js_interop';

import 'package:meu_cloud/core/platform/browser_files.dart' as conditional;
import 'package:meu_cloud/core/platform/browser_files_web.dart';
import 'package:meu_cloud/core/platform/local_files.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

web.File _file(String name, String content) =>
    web.File(<JSAny>[content.toJS].toJS, name);

web.DragEvent _drag(String type, web.DataTransfer data) => web.DragEvent(
  type,
  web.DragEventInit(dataTransfer: data, bubbles: true, cancelable: true),
);

Future<String> _read(LocalFile file, int start, int end) async =>
    utf8.decode(await file.openRead(start, end).first);

void main() {
  test('no browser, o import condicional dá a implementação web', () {
    expect(conditional.createBrowserFiles(), isA<BrowserFilesWeb>());
  });

  test('lê só o pedaço pedido do ficheiro', () async {
    final local = localFileFromBlob(_file('a.txt', 'abcdefghij'), 'P/a.txt');
    expect(local.size, 10);
    expect(local.folder, 'P');
    expect(await _read(local, 2, 5), 'cde');
    expect(await _read(local, 0, 10), 'abcdefghij');
  });

  group('arrastar e largar', () {
    late List<bool> overs;
    late List<Future<FolderPick>> drops;
    late void Function() stop;

    setUp(() {
      overs = [];
      drops = [];
      stop = BrowserFilesWeb().listenForDrops(
        onDragOver: overs.add,
        onDrop: drops.add,
      );
    });
    tearDown(() => stop());

    web.DataTransfer withFile(String name, String content) {
      final data = web.DataTransfer();
      data.items.add(_file(name, content));
      return data;
    }

    test(
      'arrastar ficheiros por cima: aceita (preventDefault) e avisa',
      () async {
        final event = _drag('dragover', withFile('a.txt', 'x'));
        web.document.dispatchEvent(event);
        expect(event.defaultPrevented, isTrue);
        expect(overs, [true]);
        // Sem mais "dragover", conclui-se que saiu da página.
        await Future<void>.delayed(const Duration(milliseconds: 400));
        expect(overs, [true, false]);
      },
    );

    test('largar entrega os ficheiros (com o conteúdo)', () async {
      final event = _drag('drop', withFile('nota.txt', 'olá mundo'));
      web.document.dispatchEvent(event);
      expect(event.defaultPrevented, isTrue);
      expect(drops, hasLength(1));
      final pick = await drops.single;
      expect(pick.files.single.relativePath, 'nota.txt');
      expect(
        await _read(pick.files.single, 0, pick.files.single.size),
        'olá mundo',
      );
    });

    test('arrastar texto (não ficheiros) é ignorado', () {
      final data = web.DataTransfer()..setData('text/plain', 'só texto');
      final event = _drag('dragover', data);
      web.document.dispatchEvent(event);
      expect(event.defaultPrevented, isFalse);
      expect(overs, isEmpty);
    });

    test('depois de parar, deixa de reagir', () {
      stop();
      final event = _drag('drop', withFile('a.txt', 'x'));
      web.document.dispatchEvent(event);
      expect(drops, isEmpty);
      stop = () {}; // o tearDown não precisa de parar outra vez
    });
  });
}
