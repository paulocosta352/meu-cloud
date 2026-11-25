import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/features/files/file_entry.dart';
import 'package:meu_cloud/features/files/file_sort.dart';

FileEntry _f(String name, {int size = 0, int day = 1, int? items}) => FileEntry(
  name: name,
  path: name,
  isFolder: items != null,
  size: items == null ? size : null,
  itemCount: items,
  modifiedAt: DateTime.utc(2026, 1, day),
);

List<String> _names(List<FileEntry> l) => l.map((e) => e.name).toList();

void main() {
  final entries = [
    _f('foto10.jpg', size: 300, day: 3),
    _f('Foto2.png', size: 100, day: 1),
    _f('zeta', items: 1, day: 2),
    _f('nota.txt', size: 200, day: 2),
    _f('Alfa', items: 5, day: 1),
  ];

  test(
    'por defeito: pastas primeiro, nome em ordem natural sem maiúsculas',
    () {
      expect(_names(const FileSort().apply(entries)), [
        'Alfa',
        'zeta',
        'Foto2.png',
        'foto10.jpg',
        'nota.txt',
      ]);
    },
  );

  test('nome crescente: foto2 antes de foto10', () {
    final sorted = _names(const FileSort().apply(entries));
    expect(sorted.indexOf('Foto2.png'), lessThan(sorted.indexOf('foto10.jpg')));
    expect(sorted.take(2), ['Alfa', 'zeta']);
  });

  test('nome decrescente mantém as pastas primeiro', () {
    expect(_names(const FileSort(ascending: false).apply(entries)), [
      'zeta',
      'Alfa',
      'nota.txt',
      'foto10.jpg',
      'Foto2.png',
    ]);
  });

  test('por tamanho: ficheiros por bytes, pastas por número de itens', () {
    expect(_names(const FileSort(field: SortField.size).apply(entries)), [
      'zeta',
      'Alfa',
      'Foto2.png',
      'nota.txt',
      'foto10.jpg',
    ]);
  });

  test('por data decrescente', () {
    expect(
      _names(
        const FileSort(
          field: SortField.modified,
          ascending: false,
        ).apply(entries),
      ),
      ['zeta', 'Alfa', 'foto10.jpg', 'nota.txt', 'Foto2.png'],
    );
  });

  test('por tipo (extensão); empates desempatam pelo nome', () {
    final list = [_f('b.txt'), _f('a.txt'), _f('c.jpg')];
    expect(_names(const FileSort(field: SortField.type).apply(list)), [
      'c.jpg',
      'a.txt',
      'b.txt',
    ]);
  });

  test('toggle: mesma coluna inverte; outra coluna começa crescente', () {
    const sort = FileSort(field: SortField.size, ascending: false);
    expect(sort.toggle(SortField.size).ascending, isTrue);
    final other = sort.toggle(SortField.name);
    expect(other.field, SortField.name);
    expect(other.ascending, isTrue);
  });

  test('não altera a lista original', () {
    final copy = [...entries];
    const FileSort(field: SortField.size).apply(entries);
    expect(entries, copy);
  });

  test('ViewMode.isGrid só para ícones', () {
    expect(ViewMode.details.isGrid, isFalse);
    expect(ViewMode.list.isGrid, isFalse);
    expect(ViewMode.mediumIcons.isGrid, isTrue);
    expect(ViewMode.largeIcons.isGrid, isTrue);
  });

  group('FileEntry', () {
    test('extension em minúsculas; pastas e nomes sem ponto não têm', () {
      expect(_f('A.JPG').extension, 'jpg');
      expect(_f('LEIAME').extension, '');
      expect(_f('.bashrc').extension, '');
      expect(_f('pasta.x', items: 0).extension, '');
    });

    test('isNonEmptyFolder e hasPreview', () {
      expect(_f('p', items: 2).isNonEmptyFolder, isTrue);
      expect(_f('p', items: 0).isNonEmptyFolder, isFalse);
      expect(_f('a.txt').isNonEmptyFolder, isFalse);
      final img = FileEntry.fromJson({
        'name': 'a.jpg',
        'path': 'a.jpg',
        'type': 'file',
        'size': 1,
        'mimeType': 'image/jpeg',
        'modifiedAt': '2026-01-01T00:00:00Z',
      });
      expect(img.hasPreview, isTrue);
    });

    test('fromJson lê itemCount', () {
      final e = FileEntry.fromJson({
        'name': 'p',
        'path': 'p',
        'type': 'folder',
        'itemCount': 4,
        'modifiedAt': '2026-01-01T00:00:00Z',
      });
      expect(e.itemCount, 4);
    });
  });
}
