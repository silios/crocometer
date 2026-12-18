// Tests the HTTP client against a throwaway server on localhost that behaves like the ESP32.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:walkpad/export.dart';
import 'package:walkpad/format.dart';
import 'package:walkpad/walkpad_api.dart';

void main() {
  late HttpServer server;
  final acked = <String>[], resets = <String>[];

  Map<String, dynamic> fakeSession(int id, {required int synced}) => {
    'id': id,
    'start': 1797596444,
    'end': 1797596564,
    'steps': 197,
    'distance_m': 112,
    'avg_kmh': 3.4,
    'max_kmh': 3.5,
    'time_ok': true,
    'run_s': 120,
    'synced': synced,
  };

  setUp(() async {
    acked.clear();
    resets.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) {
      final res = req.response;
      if (req.uri.path == '/status') {
        res.write(
          jsonEncode({
            'state': 'running',
            'speed_kmh': 3.0,
            'time_ok': true,
            'fw': '0.2.0',
            'session': {'start': 1, 'steps': 12, 'distance_m': 9},
            'today': {
              'steps': 400,
              'distance_m': 250,
              'seconds': 300,
              'sessions': 2,
            },
          }),
        );
      } else if (req.uri.path == '/sessions' &&
          req.uri.queryParameters['all'] == '1') {
        res.write(
          jsonEncode([fakeSession(1, synced: 1), fakeSession(2, synced: 0)]),
        );
      } else if (req.uri.path == '/reset' && req.method == 'POST') {
        resets.add('current');
        res.write('{"ok":true}');
      } else if (req.uri.path == '/sessions') {
        res.write(
          jsonEncode([
            {
              'id': 2,
              'start': 1797596444,
              'end': 1797596564,
              'steps': 197,
              'distance_m': 112,
              'avg_kmh': 3.4,
              'max_kmh': 3.5,
              'time_ok': true,
              'run_s': 120,
              'synced': 0,
            },
          ]),
        );
      } else if (req.uri.path == '/ack' && req.method == 'POST') {
        acked.add(req.uri.queryParameters['id']!);
        res.write('{"acked":1}');
      } else {
        res.statusCode = 404;
      }
      res.close();
    });
  });

  tearDown(() => server.close(force: true));

  String base() => 'http://127.0.0.1:${server.port}';

  test('normalizeBase adds a scheme and drops trailing slashes', () {
    expect(normalizeBase('192.168.1.50'), 'http://192.168.1.50');
    expect(normalizeBase(' http://walkpad.local/ '), 'http://walkpad.local');
    expect(normalizeBase(''), '');
  });

  test('status and sessions are parsed', () async {
    final api = WalkpadApi([base()]);
    final st = await api.status();
    expect(st.running, true);
    expect(st.sessionSteps, 12);
    expect(st.todaySteps, 400);
    final list = await api.unsynced();
    expect(list.single.id, 2);
    expect(list.single.steps, 197);
    expect(list.single.timeOk, true);
    expect(
      list.single.endTime.difference(list.single.startTime).inSeconds,
      120,
    );
  });

  test('the second address is used when the first one is down', () async {
    final api = WalkpadApi(['http://127.0.0.1:1', base()]);
    expect((await api.status()).fw, '0.2.0');
  });

  test('ack posts the session id', () async {
    await WalkpadApi([base()]).ack(7);
    expect(acked, ['7']);
  });

  test('no reachable address is an error', () async {
    final api = WalkpadApi(['http://127.0.0.1:1']);
    expect(api.status(), throwsA(anything));
  });

  test('all() returns synced and unsynced walks', () async {
    final list = await WalkpadApi([base()]).all();
    expect(list.map((s) => s.synced), [true, false]);
    expect(list.first.runS, 120);
  });

  test('resetCurrent posts to /reset', () async {
    await WalkpadApi([base()]).resetCurrent();
    expect(resets, ['current']);
  });

  test('status carries the live details', () async {
    final st = await WalkpadApi([base()]).status();
    expect(st.todaySeconds, 300);
    expect(st.todaySessions, 2);
    expect(st.sessionMeters, 9);
  });

  test('CSV export has a header and one row per walk', () async {
    final list = await WalkpadApi([base()]).all();
    final lines = sessionsToCsv(list).trim().split('\n');
    expect(lines.first, startsWith('id,start,end,start_iso'));
    expect(lines.length, 3);
    expect(lines[1], contains(',197,112,'));
    expect(lines[1], endsWith(',true,true'));
    expect(lines[2], endsWith(',true,false'));
  });

  test('JSON export keeps the pad field names', () async {
    final list = await WalkpadApi([base()]).all();
    final back = jsonDecode(sessionsToJson(list)) as List;
    expect(back.length, 2);
    expect(back.first['distance_m'], 112);
    expect(back.first['synced'], 1);
  });

  test('duration and distance formatting', () {
    expect(fmtDuration(125), '2:05');
    expect(fmtDuration(3725), '1:02:05');
    expect(fmtKm(1234), '1.23');
  });
}
