import 'package:flutter_test/flutter_test.dart';
import 'package:meu_cloud/core/format/transfer_stats.dart';

void main() {
  late DateTime now;
  late TransferStats stats;

  setUp(() {
    now = DateTime(2026);
    stats = TransferStats(clock: () => now);
  });

  void at(int ms, int done, [int total = 10000]) {
    now = DateTime(2026).add(Duration(milliseconds: ms));
    stats.update(done, total);
  }

  test('sem amostras suficientes: velocidade 0 e sem tempo restante', () {
    at(0, 0);
    expect(stats.bytesPerSecond, 0);
    expect(stats.remaining, isNull);
  });

  test('calcula a fração, a velocidade e o tempo restante', () {
    at(0, 0);
    at(1000, 1000);
    expect(stats.fraction, 0.1);
    expect(stats.bytesPerSecond, 1000);
    expect(stats.remaining, const Duration(seconds: 9));
  });

  test('a velocidade usa só a janela recente (3 s)', () {
    at(0, 0);
    at(1000, 100); // início lento (100 B/s)
    at(5000, 4100); // depois 1000 B/s
    at(6000, 5100);
    // As amostras antigas saem da janela: conta só o ritmo recente.
    expect(stats.bytesPerSecond, 1000);
  });

  test('total desconhecido: sem fração nem tempo restante', () {
    at(0, 0, -1);
    at(1000, 500, -1);
    expect(stats.fraction, isNull);
    expect(stats.bytesPerSecond, 500);
    expect(stats.remaining, isNull);
  });

  test('fração limitada a 1.0', () {
    at(0, 200, 100);
    expect(stats.fraction, 1.0);
  });
}
