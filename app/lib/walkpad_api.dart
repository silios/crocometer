// Talks to the walking pad over plain HTTP (dart:io only, no extra packages).
// Endpoints are the ones the ESP32 firmware serves: /status, /sessions, /ack.
import 'dart:convert';
import 'dart:io';

/// One finished walk as the ESP32 reports it. Times are UTC epoch seconds.
class WalkSession {
  WalkSession(Map<String, dynamic> j)
    : id = (j['id'] as num).toInt(),
      start = (j['start'] as num).toInt(),
      end = (j['end'] as num).toInt(),
      steps = (j['steps'] as num).toInt(),
      distanceM = (j['distance_m'] as num).toDouble(),
      avgKmh = (j['avg_kmh'] as num).toDouble(),
      maxKmh = (j['max_kmh'] as num).toDouble(),
      runS = ((j['run_s'] ?? 0) as num).toInt(),
      synced = j['synced'] == 1 || j['synced'] == true,
      timeOk = j['time_ok'] == true;

  final int id, start, end, steps;
  final int runS; // seconds the belt actually ran
  final double distanceM, avgKmh, maxKmh;
  final bool synced; // already handed to Health Connect

  /// False when the pad's clock was not synced during the walk: start/end are then unusable.
  final bool timeOk;

  /// Same field names as the pad's own JSON, so an export looks like what the pad reports.
  Map<String, dynamic> toJson() => {
    'id': id,
    'start': start,
    'end': end,
    'steps': steps,
    'distance_m': distanceM.round(),
    'avg_kmh': avgKmh,
    'max_kmh': maxKmh,
    'time_ok': timeOk,
    'run_s': runS,
    'synced': synced ? 1 : 0,
  };

  DateTime get startTime =>
      DateTime.fromMillisecondsSinceEpoch(start * 1000, isUtc: true).toLocal();
  DateTime get endTime =>
      DateTime.fromMillisecondsSinceEpoch(end * 1000, isUtc: true).toLocal();
}

class PadStatus {
  PadStatus(Map<String, dynamic> j)
    : running = j['state'] == 'running',
      speedKmh = (j['speed_kmh'] as num).toDouble(),
      fw = '${j['fw']}',
      timeOk = j['time_ok'] == true,
      sessionStart = j['session'] == null
          ? null
          : (j['session']['start'] as num).toInt(),
      sessionSteps = j['session'] == null
          ? null
          : (j['session']['steps'] as num).toInt(),
      sessionMeters = j['session'] == null
          ? 0
          : (j['session']['distance_m'] as num).toDouble(),
      todaySteps = (j['today']['steps'] as num).toInt(),
      todayMeters = (j['today']['distance_m'] as num).toDouble(),
      todaySeconds = (j['today']['seconds'] as num).toInt(),
      todaySessions = (j['today']['sessions'] as num).toInt();

  final bool running, timeOk;
  final double speedKmh;
  final String fw;
  final int? sessionStart, sessionSteps; // null when no session is running
  final double sessionMeters, todayMeters;
  final int todaySteps, todaySeconds, todaySessions;
}

class WalkpadApi {
  /// [bases] are tried in order, e.g. http://walkpad.local first, then the IP fallback.
  WalkpadApi(this.bases);
  final List<String> bases;

  final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 4);

  /// Runs one request against each base address until one answers.
  Future<String> _request(String method, String path) async {
    Object? lastError;
    for (final base in bases) {
      try {
        final req = await _http
            .openUrl(method, Uri.parse(base + path))
            .timeout(const Duration(seconds: 5));
        final res = await req.close().timeout(const Duration(seconds: 8));
        final body = await res.transform(utf8.decoder).join();
        if (res.statusCode != 200) {
          throw HttpException('HTTP ${res.statusCode}');
        }
        return body;
      } catch (e) {
        lastError = e;
      }
    }
    throw lastError ?? const SocketException('no address set');
  }

  Future<PadStatus> status() async =>
      PadStatus(jsonDecode(await _request('GET', '/status')));

  Future<List<WalkSession>> unsynced() async {
    final list = jsonDecode(await _request('GET', '/sessions')) as List;
    return [for (final j in list) WalkSession(j as Map<String, dynamic>)];
  }

  /// Every stored walk, synced or not, for the history.
  Future<List<WalkSession>> all() async {
    final list = jsonDecode(await _request('GET', '/sessions?all=1')) as List;
    return [for (final j in list) WalkSession(j as Map<String, dynamic>)];
  }

  /// Drops the running walk without saving it (the pad starts counting from zero).
  Future<void> resetCurrent() => _request('POST', '/reset');

  /// Tells the pad this session is safely in Health Connect.
  Future<void> ack(int id) => _request('POST', '/ack?id=$id');
}

/// Makes "192.168.1.50" or "walkpad.local" usable as a base URL.
String normalizeBase(String raw) {
  var s = raw.trim();
  if (s.isEmpty) return '';
  if (!s.contains('://')) s = 'http://$s';
  while (s.endsWith('/')) {
    s = s.substring(0, s.length - 1);
  }
  return s;
}
