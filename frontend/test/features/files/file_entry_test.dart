import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/features/files/file_entry.dart';

Map<String, dynamic> _json({String type = 'file', String? mime, int? size}) => {
  'name': 'a.jpg',
  'path': 'fotos/a.jpg',
  'type': type,
  'size': size,
  'mimeType': mime,
  'modifiedAt': '2026-01-02T03:04:05.000Z',
};

FileEntry _entry(String? mime) => FileEntry(
  name: 'x',
  path: 'x',
  isFolder: false,
  modifiedAt: DateTime.utc(2026),
  mimeType: mime,
);

void main() {
  group('FileEntry.fromJson', () {
    test('lê um ficheiro com todos os campos', () {
      final e = FileEntry.fromJson(_json(mime: 'image/jpeg', size: 1234));
      expect(e.name, 'a.jpg');
      expect(e.path, 'fotos/a.jpg');
      expect(e.isFolder, isFalse);
      expect(e.size, 1234);
      expect(e.mimeType, 'image/jpeg');
      expect(e.modifiedAt, DateTime.utc(2026, 1, 2, 3, 4, 5));
    });

    test('type "folder" dá isFolder true e opcionais a null', () {
      final e = FileEntry.fromJson(_json(type: 'folder'));
      expect(e.isFolder, isTrue);
      expect(e.size, isNull);
      expect(e.mimeType, isNull);
    });
  });

  group('isImage / isVideo', () {
    test('image/* é imagem e não é vídeo', () {
      expect(_entry('image/png').isImage, isTrue);
      expect(_entry('image/png').isVideo, isFalse);
    });

    test('video/* é vídeo e não é imagem', () {
      expect(_entry('video/mp4').isVideo, isTrue);
      expect(_entry('video/mp4').isImage, isFalse);
    });

    test('outros tipos não são imagem nem vídeo', () {
      expect(_entry('application/pdf').isImage, isFalse);
      expect(_entry('application/pdf').isVideo, isFalse);
    });

    test('mimeType null não é imagem nem vídeo', () {
      expect(_entry(null).isImage, isFalse);
      expect(_entry(null).isVideo, isFalse);
    });
  });
}
