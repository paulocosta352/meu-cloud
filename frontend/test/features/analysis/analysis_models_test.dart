import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/features/analysis/analysis_models.dart';

import '../../helpers/analysis_json.dart';

void main() {
  group('AnalyzedFile', () {
    test('lê caminho, tamanho e data', () {
      final f = AnalyzedFile.fromJson(
        analyzedFileJson('a/b/c.txt', 42, modifiedAt: '2025-05-06T07:08:09Z'),
      );
      expect(f.path, 'a/b/c.txt');
      expect(f.size, 42);
      expect(f.modifiedAt, DateTime.utc(2025, 5, 6, 7, 8, 9));
    });

    test('name é a última parte do caminho e folder a pasta', () {
      final f = AnalyzedFile.fromJson(analyzedFileJson('a/b/c.txt', 1));
      expect(f.name, 'c.txt');
      expect(f.folder, 'a/b');
    });

    test('ficheiro na raiz tem folder vazio', () {
      final f = AnalyzedFile.fromJson(analyzedFileJson('c.txt', 1));
      expect(f.name, 'c.txt');
      expect(f.folder, '');
    });

    test('aceita tamanho decimal (num) e converte para int', () {
      final f = AnalyzedFile.fromJson({
        'path': 'x',
        'size': 5.0,
        'modifiedAt': '2026-01-01T00:00:00Z',
      });
      expect(f.size, 5);
    });
  });

  group('DuplicateGroup', () {
    test('lê tamanho, espaço desperdiçado e ficheiros pela ordem', () {
      final g = DuplicateGroup.fromJson(
        duplicateGroupJson(10, [
          analyzedFileJson('velho.txt', 10),
          analyzedFileJson('novo.txt', 10),
          analyzedFileJson('outro.txt', 10),
        ]),
      );
      expect(g.size, 10);
      expect(g.wastedBytes, 20);
      expect(g.files.map((f) => f.path), [
        'velho.txt',
        'novo.txt',
        'outro.txt',
      ]);
    });
  });

  group('AnalysisResult.fromJson', () {
    test('lê totais, listas e duplicados', () {
      final r = AnalysisResult.fromJson(
        analysisResultJson(
          duplicates: [
            duplicateGroupJson(5, [
              analyzedFileJson('a', 5),
              analyzedFileJson('b', 5),
            ]),
          ],
        ),
      );
      expect(r.totalBytes, 3000);
      expect(r.totalFiles, 4);
      expect(r.largest.single.path, 'fotos/grande.jpg');
      expect(r.oldest.single.path, 'velho.txt');
      expect(r.duplicates, hasLength(1));
      expect(r.duplicateBytes, 5);
      expect(r.finishedAt, DateTime.utc(2026, 11, 28, 12));
    });

    test('byKind tem todos os tipos, com os valores certos', () {
      final r = AnalysisResult.fromJson(analysisResultJson());
      expect(r.byKind.keys, unorderedEquals(FileKind.values));
      expect(r.byKind[FileKind.image]!.bytes, 2000);
      expect(r.byKind[FileKind.image]!.files, 2);
      expect(r.byKind[FileKind.document]!.files, 2);
      expect(r.byKind[FileKind.video]!.bytes, 0);
    });

    test('tipos em falta no byKind ficam a zero', () {
      final r = AnalysisResult.fromJson(
        analysisResultJson(
          byKind: {
            'audio': {'bytes': 7, 'files': 1},
          },
        ),
      );
      expect(r.byKind[FileKind.audio]!.bytes, 7);
      for (final k in FileKind.values.where((k) => k != FileKind.audio)) {
        expect(r.byKind[k]!.bytes, 0, reason: k.name);
        expect(r.byKind[k]!.files, 0, reason: k.name);
      }
    });

    test('byKind vazio dá todos os tipos a zero', () {
      final r = AnalysisResult.fromJson(
        analysisResultJson(byKind: <String, dynamic>{}),
      );
      expect(
        r.byKind.values.every((k) => k.bytes == 0 && k.files == 0),
        isTrue,
      );
    });

    test('listas vazias', () {
      final r = AnalysisResult.fromJson(
        analysisResultJson(largest: [], oldest: []),
      );
      expect(r.largest, isEmpty);
      expect(r.oldest, isEmpty);
      expect(r.duplicates, isEmpty);
    });
  });

  group('AnalysisStatus.fromJson', () {
    test('estado a correr tem running e progresso', () {
      final s = AnalysisStatus.fromJson(
        analysisStatusJson(
          'hashing',
          scannedFiles: 12,
          hashedBytes: 50,
          bytesToHash: 200,
        ),
      );
      expect(s.state, 'hashing');
      expect(s.running, isTrue);
      expect(s.scannedFiles, 12);
      expect(s.hashedBytes, 50);
      expect(s.bytesToHash, 200);
      expect(s.result, isNull);
    });

    test('scanning também é "a correr"', () {
      expect(
        AnalysisStatus.fromJson(analysisStatusJson('scanning')).running,
        isTrue,
      );
    });

    test('done com resultado', () {
      final s = AnalysisStatus.fromJson(
        analysisStatusJson('done', result: analysisResultJson()),
      );
      expect(s.running, isFalse);
      expect(s.result, isNotNull);
      expect(s.result!.totalFiles, 4);
    });

    test('result null fica null', () {
      final s = AnalysisStatus.fromJson(analysisStatusJson('idle'));
      expect(s.result, isNull);
      expect(s.running, isFalse);
    });

    test('failed guarda a mensagem de erro', () {
      final s = AnalysisStatus.fromJson(
        analysisStatusJson('failed', error: 'disco avariado'),
      );
      expect(s.state, 'failed');
      expect(s.error, 'disco avariado');
      expect(s.running, isFalse);
    });

    test('campos em falta ficam com valores por omissão', () {
      final s = AnalysisStatus.fromJson(<String, dynamic>{});
      expect(s.state, 'idle');
      expect(s.scannedFiles, 0);
      expect(s.hashedBytes, 0);
      expect(s.bytesToHash, 0);
      expect(s.error, isNull);
      expect(s.result, isNull);
    });
  });

  group('FolderUsage', () {
    test('name é a última parte do caminho', () {
      const f = FolderUsage('a/b/fundo', 10, 2);
      expect(f.name, 'fundo');
      expect(f.bytes, 10);
      expect(f.files, 2);
    });

    test('pasta na raiz: name igual ao caminho', () {
      expect(const FolderUsage('A', 1, 1).name, 'A');
    });
  });
}
