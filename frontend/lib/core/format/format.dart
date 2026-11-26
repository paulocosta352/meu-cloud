/// Formatação de tamanhos, velocidades e durações para mostrar ao utilizador.
library;

import '../../l10n/l10n.dart';

const _units = ['B', 'KB', 'MB', 'GB', 'TB', 'PB'];

/// 1536 -> "1,5 KB". Usa base 1024 e o separador decimal da língua.
String formatBytes(num bytes) {
  if (bytes < 1024) return '${bytes.round()} B';
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < _units.length - 1) {
    value /= 1024;
    unit++;
  }
  final digits = value >= 100 ? 0 : 1;
  return '${value.toStringAsFixed(digits).replaceAll('.', strings.decimalSeparator)} ${_units[unit]}';
}

/// Bytes por segundo -> "12,3 MB/s".
String formatSpeed(double bytesPerSecond) => '${formatBytes(bytesPerSecond)}/s';

/// Prazo legível em horas ou dias: "1 hora", "2 horas", "1 dia", "30 dias".
String formatHours(int hours) {
  if (hours % 24 == 0) {
    return strings.durationDays(hours ~/ 24);
  }
  return strings.durationHours(hours);
}

/// Tempo restante legível: "8 s", "2 min 05 s", "1 h 03 min".
String formatRemaining(Duration d) {
  final s = d.inSeconds;
  if (s < 60) return '$s s';
  if (s < 3600) {
    return '${d.inMinutes} min ${(s % 60).toString().padLeft(2, '0')} s';
  }
  return '${d.inHours} h ${(d.inMinutes % 60).toString().padLeft(2, '0')} min';
}
