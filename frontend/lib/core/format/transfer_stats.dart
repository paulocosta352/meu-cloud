/// Computes the speed and time remaining of a transfer (upload/download).
///
/// Speed is averaged over the last [window] (3 s by default): it reacts quickly to
/// network changes without "jumping" on every chunk received.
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

  /// Records progress: [done] bytes of [total] (total <= 0 = unknown).
  void update(int done, int total) {
    this.done = done;
    this.total = total;
    final now = _clock();
    _samples.add((now, done));
    // Always keep at least one sample older than the window, as a starting point.
    while (_samples.length > 2 && now.difference(_samples[1].$1) >= window) {
      _samples.removeAt(0);
    }
  }

  /// 0.0 to 1.0, or `null` if the total is unknown.
  double? get fraction => total > 0 ? (done / total).clamp(0.0, 1.0) : null;

  /// Bytes per second (0 until there is enough data).
  double get bytesPerSecond {
    if (_samples.length < 2) return 0;
    final (t0, b0) = _samples.first;
    final (t1, b1) = _samples.last;
    final ms = t1.difference(t0).inMilliseconds;
    if (ms <= 0) return 0;
    return (b1 - b0) * 1000 / ms;
  }

  /// Time remaining at the current rate, or `null` if it can't be estimated.
  Duration? get remaining {
    final speed = bytesPerSecond;
    if (total <= 0 || speed <= 0) return null;
    final left = (total - done).clamp(0, total);
    return Duration(seconds: (left / speed).ceil());
  }
}
