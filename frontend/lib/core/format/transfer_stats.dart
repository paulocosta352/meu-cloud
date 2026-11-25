/// Calcula a velocidade e o tempo restante de uma transferência (upload/download).
///
/// A velocidade é a média dos últimos [window] (por defeito 3 s): reage depressa a
/// mudanças na rede sem "saltar" a cada pedaço recebido.
class TransferStats {
  TransferStats({
    DateTime Function()? clock,
    this.window = const Duration(seconds: 3),
  }) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final Duration window;
  final List<(DateTime, int)> _samples = [];

  int done = 0;
  int total = 0;

  /// Regista o progresso: [done] bytes de [total] (total <= 0 = desconhecido).
  void update(int done, int total) {
    this.done = done;
    this.total = total;
    final now = _clock();
    _samples.add((now, done));
    // Guarda sempre pelo menos uma amostra anterior à janela, como ponto de partida.
    while (_samples.length > 2 && now.difference(_samples[1].$1) >= window) {
      _samples.removeAt(0);
    }
  }

  /// 0.0 a 1.0, ou `null` se o total for desconhecido.
  double? get fraction => total > 0 ? (done / total).clamp(0.0, 1.0) : null;

  /// Bytes por segundo (0 enquanto não houver dados suficientes).
  double get bytesPerSecond {
    if (_samples.length < 2) return 0;
    final (t0, b0) = _samples.first;
    final (t1, b1) = _samples.last;
    final ms = t1.difference(t0).inMilliseconds;
    if (ms <= 0) return 0;
    return (b1 - b0) * 1000 / ms;
  }

  /// Tempo que falta ao ritmo atual, ou `null` se não for possível estimar.
  Duration? get remaining {
    final speed = bytesPerSecond;
    if (total <= 0 || speed <= 0) return null;
    final left = (total - done).clamp(0, total);
    return Duration(seconds: (left / speed).ceil());
  }
}
