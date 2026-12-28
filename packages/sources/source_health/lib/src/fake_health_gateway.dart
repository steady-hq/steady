import 'package:steady_core/steady_core.dart';

import 'glucose_save.dart';
import 'health_gateway.dart';

/// A [HealthGateway] held in memory, for tests and headless e2e runs.
/// Set the fields to put the fake in the state a test needs.
final class FakeHealthGateway implements HealthGateway {
  FakeHealthGateway({
    this.platform = HealthPlatform.appleHealth,
    this.availabilityValue = HealthAvailability.available,
    this.grant = true,
    List<HealthGlucoseSample> glucose = const [],
    List<HealthActivityRecord> activity = const [],
  }) : glucose = [...glucose],
       activity = [...activity];

  @override
  HealthPlatform platform;
  HealthAvailability availabilityValue;

  /// What the permission sheet answers.
  bool grant;

  /// What [hasGlucoseAccess] answers. Null mirrors iOS.
  bool? access;

  /// When true, reads report that access is off (Health Connect).
  bool readDenied = false;

  /// When set, every read throws it.
  SourceException? failure;

  final List<HealthGlucoseSample> glucose;
  final List<HealthActivityRecord> activity;

  /// How many times the permission sheet was shown.
  int accessRequests = 0;
  final List<(DateTime, DateTime)> glucoseReads = [];

  @override
  Future<HealthAvailability> availability() async => availabilityValue;

  @override
  Future<bool> requestAccess() async {
    accessRequests++;
    if (grant && platform == HealthPlatform.healthConnect) access = true;
    return grant;
  }

  /// How many times the sheet for everything Steady reads was shown.
  int readAccessRequests = 0;

  @override
  Future<bool> requestReadAccess() async {
    readAccessRequests++;
    if (grant && platform == HealthPlatform.healthConnect) access = true;
    return grant;
  }

  /// How many times the workouts-only sheet was shown.
  int workoutAccessRequests = 0;
  int sleepAccessRequests = 0;
  int stepsAccessRequests = 0;

  @override
  Future<bool> requestStepsAccess() async {
    stepsAccessRequests++;
    return grant;
  }

  @override
  Future<bool> requestSleepAccess() async {
    sleepAccessRequests++;
    return grant;
  }

  @override
  Future<bool> requestWorkoutAccess() async {
    workoutAccessRequests++;
    return grant;
  }

  /// How many times the save-glucose sheet was shown.
  int writeAccessRequests = 0;

  /// What the save-glucose sheet answers.
  bool grantWrite = true;

  /// When set, saving throws it.
  SourceException? writeFailure;

  @override
  Future<bool> requestGlucoseWriteAccess() async {
    writeAccessRequests++;
    writeAccess = grantWrite;
    return grantWrite;
  }

  /// Saves each reading as a sample from Steady itself, replacing one
  /// saved before at the same time, like Health Connect does.
  @override
  Future<void> writeGlucose(List<GlucoseReading> readings) async {
    if (writeFailure != null) throw writeFailure!;
    for (final r in readings) {
      final id = glucoseSyncId(r);
      glucose
        ..removeWhere((s) => s.id == id)
        ..add(
          HealthGlucoseSample(
            id: id,
            time: r.time,
            value: r.mgdl,
            unit: HealthGlucoseUnit.mgdl,
            sourceId: steadyAppId,
            sourceName: 'Steady',
          ),
        );
    }
  }

  @override
  Future<bool?> hasGlucoseAccess() async => access;

  /// What [hasGlucoseWriteAccess] answers; the save sheet sets it to its
  /// answer. Null where the store does not tell.
  bool? writeAccess;

  @override
  Future<bool?> hasGlucoseWriteAccess() async => writeAccess;

  @override
  Future<HealthGlucoseRead> readGlucose(DateTime from, DateTime to) async {
    if (failure != null) throw failure!;
    glucoseReads.add((from, to));
    if (readDenied) return const HealthGlucoseRead([], permissionDenied: true);
    final f = from.toUtc(), t = to.toUtc();
    return HealthGlucoseRead([
      for (final s in glucose)
        if (!s.time.isBefore(f) && !s.time.isAfter(t)) s,
    ]);
  }

  @override
  Future<DateTime?> oldestGlucoseTime() async {
    if (failure != null) throw failure!;
    if (readDenied) return null;
    DateTime? oldest;
    for (final s in glucose) {
      if (oldest == null || s.time.isBefore(oldest)) oldest = s.time;
    }
    return oldest;
  }

  @override
  Future<List<HealthActivityRecord>> readActivity(
    ActivitySampleKind kind,
    DateTime from,
    DateTime to,
  ) async {
    if (failure != null) throw failure!;
    final f = from.toUtc(), t = to.toUtc();
    return [
      for (final r in activity)
        if (r.kind == kind && !r.start.isBefore(f) && !r.start.isAfter(t)) r,
    ];
  }

  /// Adds a CGM-like series: one sample every [step] from [start] for
  /// [count] samples, values from [valueAt].
  void addSeries({
    required DateTime start,
    required int count,
    Duration step = const Duration(minutes: 5),
    double Function(int i)? valueAt,
    String sourceId = 'com.example.cgm',
    String sourceName = 'Sensor app',
    HealthGlucoseUnit unit = HealthGlucoseUnit.mgdl,
  }) {
    for (var i = 0; i < count; i++) {
      glucose.add(
        HealthGlucoseSample(
          id: '$sourceId-$i-${start.millisecondsSinceEpoch}',
          time: start.add(step * i),
          value: valueAt?.call(i) ?? 100 + 30 * ((i % 24) / 24),
          unit: unit,
          sourceId: sourceId,
          sourceName: sourceName,
        ),
      );
    }
  }
}
