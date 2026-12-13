/// Human formatting for credits, sizes, rates and times.
library;

const int microsPerCredit = 1000000;

String credits(int micros, [int digits = 2]) {
  final value = micros / microsPerCredit;
  final fixed = value.toStringAsFixed(digits);
  final parts = fixed.split('.');
  final whole = _group(parts.first);
  return parts.length == 1 ? whole : '$whole.${parts[1]}';
}

String _group(String digits) {
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

String perHour(int microsPerSec) => '${credits(microsPerSec * 3600)} cr/h';

String mib(int mib) {
  if (mib >= 1024) {
    final gib = mib / 1024;
    return gib == gib.roundToDouble() ? '${gib.round()} GiB' : '${gib.toStringAsFixed(1)} GiB';
  }
  return '$mib MiB';
}

String bytesPerSec(int bps) {
  const units = ['B/s', 'KB/s', 'MB/s', 'GB/s'];
  var value = bps.toDouble();
  var unit = 0;
  while (value >= 1000 && unit < units.length - 1) {
    value /= 1000;
    unit++;
  }
  return '${value.toStringAsFixed(value < 10 ? 1 : 0)} ${units[unit]}';
}

String giB(int gib) => '$gib GiB';

String clock(int unixSecs) {
  final t = DateTime.fromMillisecondsSinceEpoch(unixSecs * 1000);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
}

String clockMs(int unixMs) {
  final t = DateTime.fromMillisecondsSinceEpoch(unixMs);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
}

String bytes(int n) {
  const units = ['B', 'KiB', 'MiB', 'GiB', 'TiB'];
  var value = n.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(unit >= 3 ? 1 : 0)} ${units[unit]}';
}

String percent(double v, [int digits = 2]) => '${v.toStringAsFixed(digits)} %';

/// Cap a list to its last [max] entries without mutating the input.
List<T> tail<T>(List<T> items, int max) => items.length <= max ? items : items.sublist(items.length - max);
