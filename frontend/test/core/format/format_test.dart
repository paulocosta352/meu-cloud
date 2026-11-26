import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/format/format.dart';

void main() {
  group('formatBytes', () {
    test('bytes sem casas decimais', () {
      expect(formatBytes(0), '0 B');
      expect(formatBytes(1023), '1023 B');
    });
    test('unidades com vírgula decimal', () {
      expect(formatBytes(1536), '1,5 KB');
      expect(formatBytes(5 * 1024 * 1024), '5,0 MB');
      expect(formatBytes(1.25 * 1024 * 1024 * 1024), '1,3 GB');
    });
    test('a partir de 100 não mostra casas decimais', () {
      expect(formatBytes(250 * 1024 * 1024), '250 MB');
    });
    test('TB', () {
      expect(formatBytes(2 * 1024 * 1024 * 1024 * 1024), '2,0 TB');
    });
  });

  test('formatSpeed', () {
    expect(formatSpeed(2.5 * 1024 * 1024), '2,5 MB/s');
  });

  test('formatHours: horas ou dias', () {
    expect(formatHours(1), '1 hora');
    expect(formatHours(2), '2 horas');
    expect(formatHours(24), '1 dia');
    expect(formatHours(720), '30 dias');
    expect(formatHours(36), '36 horas');
  });

  group('formatRemaining', () {
    test('segundos', () {
      expect(formatRemaining(const Duration(seconds: 8)), '8 s');
    });
    test('minutos', () {
      expect(formatRemaining(const Duration(seconds: 125)), '2 min 05 s');
    });
    test('horas', () {
      expect(formatRemaining(const Duration(minutes: 63)), '1 h 03 min');
    });
  });
}
