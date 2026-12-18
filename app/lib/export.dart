// Builds the JSON and CSV that the History tab shares. Pure functions, so they are easy to test.
import 'dart:convert';

import 'walkpad_api.dart';

String sessionsToJson(List<WalkSession> list) =>
    '${const JsonEncoder.withIndent('  ').convert([for (final s in list) s.toJson()])}\n';

String sessionsToCsv(List<WalkSession> list) {
  const cols = [
    'id',
    'start',
    'end',
    'start_iso',
    'end_iso',
    'duration_s',
    'run_s',
    'steps',
    'distance_m',
    'avg_kmh',
    'max_kmh',
    'time_ok',
    'synced',
  ];
  String iso(bool ok, int e) => ok
      ? DateTime.fromMillisecondsSinceEpoch(
          e * 1000,
          isUtc: true,
        ).toIso8601String()
      : '';
  final rows = [
    for (final s in list)
      [
        s.id,
        s.timeOk ? s.start : '',
        s.timeOk ? s.end : '',
        iso(s.timeOk, s.start),
        iso(s.timeOk, s.end),
        s.timeOk ? s.end - s.start : '',
        s.runS,
        s.steps,
        s.distanceM.round(),
        s.avgKmh,
        s.maxKmh,
        s.timeOk,
        s.synced,
      ],
  ];
  return '${[cols, ...rows].map((r) => r.join(',')).join('\n')}\n';
}
