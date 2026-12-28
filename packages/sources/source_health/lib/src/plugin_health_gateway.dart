import 'dart:io' show Platform;

import 'package:flutter/services.dart' show PlatformException;
import 'package:health/health.dart';
import 'package:steady_core/steady_core.dart';

import 'glucose_save.dart';
import 'health_connect_permissions.dart';
import 'health_gateway.dart';

/// [HealthGateway] over the `health` plugin (HealthKit on iOS, Health
/// Connect on Android). Kept thin: it only copies plugin data points into
/// gateway records and plugin errors into [SourceException]s. All rules
/// live in the mapping functions, which are tested without a device.
///
/// Glucose is saved with sync tags ([GlucoseSave]) so the store keeps one
/// sample per reading. On iOS the plugin drops them, so [appleSaver] (the
/// app's `steady/health` channel) saves there instead when given.
///
/// On Android, [healthConnectRequester] (the same channel) asks for reads
/// in one Health Connect sheet together with older history and background
/// reads, which the plugin can only ask for in sheets of their own.
final class PluginHealthGateway implements HealthGateway {
  PluginHealthGateway({
    Health? health,
    this.appleSaver,
    this.healthConnectRequester,
    this.clock = systemClock,
    bool? ios,
  }) : _health = health ?? Health(),
       _ios = ios ?? Platform.isIOS;

  final bool _ios;

  final Health _health;

  /// Saves tagged glucose to Apple Health; null leaves it to the plugin,
  /// which saves untagged samples there.
  final GlucoseSaver? appleSaver;

  /// Asks Health Connect for permission names in one sheet; null leaves
  /// asking to the plugin.
  final HealthConnectPermissionRequester? healthConnectRequester;

  /// Stamps each save's sync version.
  final Clock clock;
  bool _configured = false;

  static const _glucose = HealthDataType.BLOOD_GLUCOSE;
  static const _sleepStages = [
    HealthDataType.SLEEP_ASLEEP,
    HealthDataType.SLEEP_LIGHT,
    HealthDataType.SLEEP_DEEP,
    HealthDataType.SLEEP_REM,
  ];

  @override
  HealthPlatform get platform => Platform.isIOS
      ? HealthPlatform.appleHealth
      : HealthPlatform.healthConnect;

  Future<void> _configure() async {
    if (_configured) return;
    await _guard(_health.configure);
    _configured = true;
  }

  List<HealthDataType> _available(List<HealthDataType> types) => [
    for (final t in types)
      if (_health.isDataTypeAvailable(t)) t,
  ];

  @override
  Future<HealthAvailability> availability() async {
    if (!Platform.isAndroid) return HealthAvailability.available;
    final status = await _guard(_health.getHealthConnectSdkStatus);
    return switch (status) {
      HealthConnectSdkStatus.sdkAvailable => HealthAvailability.available,
      HealthConnectSdkStatus.sdkUnavailableProviderUpdateRequired =>
        HealthAvailability.updateRequired,
      _ => HealthAvailability.notInstalled,
    };
  }

  /// Whether reads are asked for in one Health Connect sheet of the
  /// app's own ([healthConnectRequester]).
  bool get _asksHealthConnect => !_ios && healthConnectRequester != null;

  /// Asks Health Connect for [reads], older history and background reads
  /// in one sheet.
  Future<bool> _askHealthConnect(List<HealthConnectRead> reads) async {
    await _configure();
    return _guard(() async {
      final granted = await healthConnectRequester!(
        HealthConnectPermissions.forReads(reads),
      );
      return HealthConnectPermissions.grantedAnyRead(granted);
    });
  }

  @override
  Future<bool> requestAccess() async {
    if (_asksHealthConnect) {
      return _askHealthConnect(const [HealthConnectRead.glucose]);
    }
    await _configure();
    return _guard(
      () => _health.requestAuthorization(
        const [_glucose],
        permissions: const [HealthDataAccess.READ],
      ),
    );
  }

  @override
  Future<bool> requestReadAccess() async {
    if (_asksHealthConnect) return _askHealthConnect(HealthConnectRead.values);
    await _configure();
    final types = _available([
      _glucose,
      HealthDataType.STEPS,
      HealthDataType.WORKOUT,
      ..._sleepStages,
    ]);
    return _guard(
      () => _health.requestAuthorization(
        types,
        permissions: [for (final _ in types) HealthDataAccess.READ],
      ),
    );
  }

  @override
  Future<bool> requestStepsAccess() async {
    await _configure();
    return _guard(
      () => _health.requestAuthorization(
        const [HealthDataType.STEPS],
        permissions: const [HealthDataAccess.READ],
      ),
    );
  }

  @override
  Future<bool> requestWorkoutAccess() async {
    await _configure();
    return _guard(
      () => _health.requestAuthorization(
        const [HealthDataType.WORKOUT],
        permissions: const [HealthDataAccess.READ],
      ),
    );
  }

  @override
  Future<bool> requestSleepAccess() async {
    await _configure();
    final types = _available(_sleepStages);
    return _guard(
      () => _health.requestAuthorization(
        types,
        permissions: [for (final _ in types) HealthDataAccess.READ],
      ),
    );
  }

  @override
  Future<bool> requestGlucoseWriteAccess() async {
    await _configure();
    return _guard(
      () => _health.requestAuthorization(
        const [_glucose],
        permissions: const [HealthDataAccess.READ_WRITE],
      ),
    );
  }

  @override
  Future<void> writeGlucose(List<GlucoseReading> readings) async {
    if (readings.isEmpty) return;
    final saves = glucoseSaves(readings, clock());
    final apple = appleSaver;
    if (_ios && apple != null) {
      await apple(saves);
      return;
    }
    await _configure();
    for (final s in saves) {
      final ok = await _guard(
        () => _health.writeHealthData(
          value: s.mgdl,
          unit: HealthDataUnit.MILLIGRAM_PER_DECILITER,
          type: _glucose,
          startTime: s.time,
          clientRecordId: s.syncId,
          clientRecordVersion: s.syncVersion.toDouble(),
        ),
      );
      if (!ok) {
        throw SourceException(
          SourceErrorKind.unknown,
          'Could not save the reading at ${s.time.toIso8601String()}',
        );
      }
    }
  }

  @override
  Future<bool?> hasGlucoseAccess() async {
    await _configure();
    // HealthKit never reveals read access; the plugin answers null there.
    return _guard(
      () => _health.hasPermissions(
        const [_glucose],
        permissions: const [HealthDataAccess.READ],
      ),
    );
  }

  @override
  Future<bool?> hasGlucoseWriteAccess() async {
    await _configure();
    return _guard(
      () => _health.hasPermissions(
        const [_glucose],
        permissions: const [HealthDataAccess.WRITE],
      ),
    );
  }

  @override
  Future<HealthGlucoseRead> readGlucose(DateTime from, DateTime to) async {
    await _configure();
    final samples = <HealthGlucoseSample>[];
    var denied = false;
    await _guard(() async {
      await for (final page in _health.getHealthDataPages(
        types: const [_glucose],
        startTime: from,
        endTime: to,
      )) {
        denied = denied || page.readPermissionDenied;
        for (final p in page.points) {
          final sample = glucoseSampleFromPoint(p);
          if (sample != null) samples.add(sample);
        }
      }
    });
    return HealthGlucoseRead(samples, permissionDenied: denied);
  }

  @override
  Future<DateTime?> oldestGlucoseTime() async {
    await _configure();
    return _guard(() async {
      // Pages come oldest first, so one sample of the first is enough.
      await for (final page in _health.getHealthDataPages(
        types: const [_glucose],
        startTime: DateTime.utc(2000),
        endTime: clock(),
        pageSize: 1,
      )) {
        if (page.readPermissionDenied) return null;
        if (page.points.isNotEmpty) return page.points.first.dateFrom.toUtc();
      }
      return null;
    });
  }

  @override
  Future<List<HealthActivityRecord>> readActivity(
    ActivitySampleKind kind,
    DateTime from,
    DateTime to,
  ) async {
    await _configure();
    switch (kind) {
      case ActivitySampleKind.steps:
        // Hourly totals: the store merges phone and watch steps itself.
        final points = await _guard(
          () => _health.getHealthIntervalDataFromTypes(
            startDate: from,
            endDate: to,
            types: const [HealthDataType.STEPS],
            interval: 3600,
          ),
        );
        return [for (final p in points) activityRecordFromPoint(kind, p)];
      case ActivitySampleKind.workout:
        final points = await _guard(
          () => _health.getHealthDataFromTypes(
            types: const [HealthDataType.WORKOUT],
            startTime: from,
            endTime: to,
          ),
        );
        return [for (final p in points) activityRecordFromPoint(kind, p)];
      case ActivitySampleKind.sleep:
        final points = await _guard(
          () => _health.getHealthDataFromTypes(
            types: _available(_sleepStages),
            startTime: from,
            endTime: to,
          ),
        );
        return [for (final p in points) activityRecordFromPoint(kind, p)];
    }
  }

  /// Runs a plugin call and turns its failures into [SourceException]s.
  static Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on HealthException catch (e) {
      throw SourceException(_kind(e.errorCode), e.cause);
    } on PlatformException catch (e) {
      throw SourceException(SourceErrorKind.unknown, e.message ?? e.code);
    } on UnsupportedError catch (e) {
      throw SourceException(SourceErrorKind.unavailable, e.message);
    }
  }

  static SourceErrorKind _kind(HealthErrorCode code) => switch (code) {
    HealthErrorCode.rateLimitExceeded => SourceErrorKind.rateLimited,
    HealthErrorCode.permissionDenied => SourceErrorKind.permissionDenied,
    HealthErrorCode.notSupported ||
    HealthErrorCode.unavailable ||
    HealthErrorCode.deviceLocked => SourceErrorKind.unavailable,
    _ => SourceErrorKind.unknown,
  };
}

/// Copies a plugin glucose data point into a gateway sample, or null when
/// it holds no number.
HealthGlucoseSample? glucoseSampleFromPoint(HealthDataPoint p) {
  final value = p.value;
  if (value is! NumericHealthValue) return null;
  return HealthGlucoseSample(
    id: p.uuid,
    time: p.dateFrom,
    value: value.numericValue.toDouble(),
    unit: switch (p.unit) {
      HealthDataUnit.MILLIGRAM_PER_DECILITER => HealthGlucoseUnit.mgdl,
      HealthDataUnit.MILLIMOLES_PER_LITER => HealthGlucoseUnit.mmol,
      _ => HealthGlucoseUnit.other,
    },
    sourceId: p.sourceId,
    sourceName: p.sourceName,
    userEntered: p.recordingMethod == RecordingMethod.manual,
  );
}

/// Copies a plugin steps, workout or sleep data point into a gateway
/// record of [kind].
HealthActivityRecord activityRecordFromPoint(
  ActivitySampleKind kind,
  HealthDataPoint p,
) {
  final value = p.value;
  return HealthActivityRecord(
    id: p.uuid,
    kind: kind,
    start: p.dateFrom,
    end: p.dateTo,
    value: value is NumericHealthValue ? value.numericValue.toDouble() : 0,
    sourceId: p.sourceId,
    workoutType: value is WorkoutHealthValue
        ? value.workoutActivityType.name
        : null,
  );
}
