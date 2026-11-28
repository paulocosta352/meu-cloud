import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/features/photos/photo_models.dart';

import '../../helpers/photos_json.dart';

void main() {
  group('PhotoItem.fromJson', () {
    test('lê todos os campos de uma foto com local', () {
      final p = PhotoItem.fromJson(
        photoJson('viagens/a.jpg', lat: 38.717, lon: -9.133),
      );
      expect(p.path, 'viagens/a.jpg');
      expect(p.isVideo, isFalse);
      expect(p.mimeType, 'image/jpeg');
      expect(p.takenAt, DateTime.parse('2019-07-15T12:00:00.000Z'));
      expect(p.lat, 38.717);
      expect(p.lon, -9.133);
    });

    test('um vídeo tem isVideo verdadeiro', () {
      final p = PhotoItem.fromJson(photoJson('v.mp4', kind: 'video'));
      expect(p.isVideo, isTrue);
    });

    test('lat e lon nulos ficam nulos', () {
      final p = PhotoItem.fromJson(photoJson('a.jpg'));
      expect(p.lat, isNull);
      expect(p.lon, isNull);
    });

    test('aceita coordenadas inteiras (num)', () {
      final p = PhotoItem.fromJson({
        ...photoJson('a.jpg'),
        'lat': 38,
        'lon': -9,
      });
      expect(p.lat, 38.0);
      expect(p.lon, -9.0);
    });

    test('sem mimeType numa imagem assume image/jpeg', () {
      final json = photoJson('a.jpg')..remove('mimeType');
      expect(PhotoItem.fromJson(json).mimeType, 'image/jpeg');
    });

    test('sem mimeType num vídeo assume video/mp4', () {
      final json = photoJson('v.mov', kind: 'video')..remove('mimeType');
      expect(PhotoItem.fromJson(json).mimeType, 'video/mp4');
    });

    test('mimeType do servidor tem prioridade', () {
      final p = PhotoItem.fromJson(photoJson('a.png', mimeType: 'image/png'));
      expect(p.mimeType, 'image/png');
    });
  });

  group('PhotoItem', () {
    test('hasLocation só é verdadeiro com lat e lon', () {
      expect(PhotoItem.fromJson(photoJson('a.jpg')).hasLocation, isFalse);
      expect(
        PhotoItem.fromJson({...photoJson('a.jpg'), 'lat': 1.0}).hasLocation,
        isFalse,
      );
      expect(
        PhotoItem.fromJson({...photoJson('a.jpg'), 'lon': 1.0}).hasLocation,
        isFalse,
      );
      expect(
        PhotoItem.fromJson(photoJson('a.jpg', lat: 1, lon: 2)).hasLocation,
        isTrue,
      );
    });

    test('name é a última parte do caminho', () {
      expect(PhotoItem.fromJson(photoJson('a/b/c.jpg')).name, 'c.jpg');
      expect(PhotoItem.fromJson(photoJson('c.jpg')).name, 'c.jpg');
    });

    test('toEntry cria um ficheiro com nome, caminho, data e tipo', () {
      final e = PhotoItem.fromJson(photoJson('a/b.jpg')).toEntry();
      expect(e.name, 'b.jpg');
      expect(e.path, 'a/b.jpg');
      expect(e.isFolder, isFalse);
      expect(e.modifiedAt, DateTime.parse('2019-07-15T12:00:00.000Z'));
      expect(e.isImage, isTrue);
      expect(e.hasPreview, isTrue);
    });

    test('toEntry de um vídeo é um vídeo', () {
      final e = PhotoItem.fromJson(photoJson('v.mp4', kind: 'video')).toEntry();
      expect(e.isVideo, isTrue);
    });
  });

  group('PhotosStatus.fromJson', () {
    test('lê o estado, os contadores e o erro', () {
      final s = PhotosStatus.fromJson(
        photosStatusJson('failed', scannedFiles: 4, indexed: 3, error: 'x'),
      );
      expect(s.state, 'failed');
      expect(s.scannedFiles, 4);
      expect(s.indexed, 3);
      expect(s.error, 'x');
      expect(s.scanning, isFalse);
    });

    test('scanning só é verdadeiro no estado scanning', () {
      expect(
        PhotosStatus.fromJson(photosStatusJson('scanning')).scanning,
        isTrue,
      );
      expect(PhotosStatus.fromJson(photosStatusJson('done')).scanning, isFalse);
    });

    test('campos em falta ficam com valores por defeito', () {
      final s = PhotosStatus.fromJson({});
      expect(s.state, 'idle');
      expect(s.scannedFiles, 0);
      expect(s.indexed, 0);
      expect(s.error, isNull);
    });
  });
}
