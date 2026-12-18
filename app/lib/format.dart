// Small text formatters shared by the tabs.
String _two(int v) => v.toString().padLeft(2, '0');

String fmtDuration(int seconds) {
  final s = seconds < 0 ? 0 : seconds;
  final h = s ~/ 3600, m = s % 3600 ~/ 60, x = s % 60;
  return h > 0 ? '$h:${_two(m)}:${_two(x)}' : '$m:${_two(x)}';
}

String fmtKm(double meters) => (meters / 1000).toStringAsFixed(2);

String fmtWhen(DateTime t) {
  return '${t.day}/${t.month} ${_two(t.hour)}:${_two(t.minute)}';
}
