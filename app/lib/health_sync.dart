// Writes walks into Android Health Connect with the `health` package (write only, nothing is read).
// Every record carries a client record id built from the pad's session id, so writing the same walk
// twice replaces it instead of adding a copy (Health Connect upserts on client record id + version).
import 'package:health/health.dart';

import 'walkpad_api.dart';

enum HcState { ready, needsInstall, unavailable }

class HealthSync {
  final Health _health = Health();
  bool _configured = false;

  // Workout (the walk itself), steps, and distance. The workout writes its own distance record,
  // so distance is not written a second time.
  static const _types = [
    HealthDataType.WORKOUT,
    HealthDataType.STEPS,
    HealthDataType.DISTANCE_DELTA,
  ];
  static const _access = [
    HealthDataAccess.WRITE,
    HealthDataAccess.WRITE,
    HealthDataAccess.WRITE,
  ];

  Future<void> _configure() async {
    if (_configured) return;
    await _health.configure();
    _configured = true;
  }

  /// Is Health Connect usable on this phone?
  Future<HcState> state() async {
    await _configure();
    final s = await _health.getHealthConnectSdkStatus();
    if (s == HealthConnectSdkStatus.sdkAvailable) return HcState.ready;
    if (s == HealthConnectSdkStatus.sdkUnavailableProviderUpdateRequired) {
      return HcState.needsInstall;
    }
    return HcState.unavailable;
  }

  Future<void> install() => _health.installHealthConnect();

  /// Asks for the three write permissions if they are not granted yet. False = the user said no.
  Future<bool> ensurePermission() async {
    await _configure();
    if (await _health.hasPermissions(_types, permissions: _access) == true) {
      return true;
    }
    return _health.requestAuthorization(_types, permissions: _access);
  }

  /// Writes one session. True only when Health Connect accepted every record.
  Future<bool> write(WalkSession s) async {
    final id = 'walkpad-${s.id}';
    final start = s.startTime, end = s.endTime;

    final workout = await _health.writeWorkoutData(
      activityType: HealthWorkoutActivityType.WALKING,
      start: start,
      end: end,
      totalDistance: s.distanceM
          .round(), // stored as its own distance record: "$id:distance"
      title: 'Walking pad',
      clientRecordId: id,
      clientRecordVersion: 1,
    );
    if (!workout) return false;

    return _health.writeHealthData(
      value: s.steps.toDouble(),
      type: HealthDataType.STEPS,
      startTime: start,
      endTime: end,
      clientRecordId: '$id:steps',
      clientRecordVersion: 1,
    );
  }
}
