import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/platform/browser_files.dart';
import 'package:meu_cloud/core/platform/local_files.dart';

import '../../helpers/fake_browser_files.dart';

/// Entrada largada falsa (ficheiro ou pasta), para testar a recolha sem browser.
class _Entry implements DroppedEntry {
  _Entry.file(this.name, [this.content = 'x'])
    : isDirectory = false,
      _children = const [];
  _Entry.dir(this.name, this._children) : isDirectory = true, content = '';

  @override
  final String name;
  @override
  final bool isDirectory;
  final String content;
  final List<_Entry> _children;

  @override
  Future<List<DroppedEntry>> children() async => _children;

  @override
  Future<LocalFile> file() async => memFile(name, content);
}

void main() {
  group('LocalFile', () {
    test('name e folder a partir do caminho relativo', () {
      final f = memFile('Fotos/2024/praia.jpg', 'abc');
      expect(f.name, 'praia.jpg');
      expect(f.folder, 'Fotos/2024');
      expect(f.size, 3);
      final solto = memFile('a.txt', '');
      expect(solto.name, 'a.txt');
      expect(solto.folder, '');
    });

    test('withPath muda só o caminho', () async {
      final f = memFile('a.txt', 'abcdef').withPath('X/a.txt');
      expect(f.folder, 'X');
      expect(await f.openRead(1, 4).first, 'bcd'.codeUnits);
    });
  });

  test('foldersOf: pastas que aparecem nos caminhos', () {
    expect(foldersOf(['a/b/c.txt', 'a/d.txt', 'e.txt']).toSet(), {'a', 'a/b'});
  });

  group('FolderPick.emptyFolders', () {
    test('só as pastas sem ficheiros (nem nas subpastas), da menos funda para a mais funda', () {
      final pick = FolderPick(
        files: [memFile('Fotos/2024/a.jpg', 'x')],
        folders: [
          'Fotos',
          'Fotos/2024',
          'Fotos/vazia/mais funda',
          'Fotos/vazia',
          'Outra',
        ],
      );
      expect(pick.emptyFolders, [
        'Outra',
        'Fotos/vazia',
        'Fotos/vazia/mais funda',
      ]);
    });

    test('sem pastas: nenhuma', () {
      expect(FolderPick(files: [memFile('a.txt', 'x')]).emptyFolders, isEmpty);
    });

    test('isEmpty', () {
      expect(const FolderPick(files: []).isEmpty, isTrue);
      expect(const FolderPick(files: [], folders: ['a']).isEmpty, isFalse);
    });
  });

  group('collectDropped', () {
    test('percorre pastas e subpastas, incluindo as vazias', () async {
      final pick = await collectDropped([
        _Entry.file('solto.txt', 'abc'),
        _Entry.dir('Fotos', [
          _Entry.file('a.jpg'),
          _Entry.dir('2024', [_Entry.file('b.jpg')]),
          _Entry.dir('vazia', []),
        ]),
      ]);
      expect(pick.files.map((f) => f.relativePath), [
        'solto.txt',
        'Fotos/a.jpg',
        'Fotos/2024/b.jpg',
      ]);
      expect(pick.folders, ['Fotos', 'Fotos/2024', 'Fotos/vazia']);
      expect(pick.emptyFolders, ['Fotos/vazia']);
      expect(pick.files.first.size, 3);
    });

    test('nada largado', () async {
      expect((await collectDropped([])).isEmpty, isTrue);
    });
  });

  test(
    'fora do browser não há BrowserFiles (o import condicional usa o stub)',
    () {
      expect(createBrowserFiles(), isNull);
    },
  );
}
