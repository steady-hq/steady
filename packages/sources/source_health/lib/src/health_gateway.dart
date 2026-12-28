import 'package:meta/meta.dart';
import 'package:steady_core/steady_core.dart';

import 'glucose_save.dart';

/// Which health store the phone has.
enum HealthPlatform {
  appleHealth('Apple Health'),
  healthConnect('Health Connect');

  const HealthPlatform(this.label);

  /// The store's product name, for setup and diagnostics texts.
  final String label;
}

/// The bundle id (iOS) and package name (Android) Steady writes to the
/// health store as. Samples from it are Steady's own saves: read back as
/// health glucose (see `mapGlucoseSamples`), never taken for another
/// app's when saving.
const steadyAppId = 'io.github.aliaksandrkazarez.steady';

/// Whether the health store can be used on this phone.
enum HealthAvailability {
  available,

  /// Health Connect is missing (Android 13 and lower).
  notInstalled,

  /// Health Connect is installed but too old.
  updateRequired,

  /// The device has no health store at all, for example some iPads.
  unsupported,
}

/// The unit a glucose sample was stored in.
enum HealthGlucoseUnit { mgdl, mmol, other }

/// One blood glucose sample as the health store holds it, before mapping.
/// The gateway copies plugin data points into these so the mapping logic
/// can be tested without the plugin.
@immutable
final class HealthGlucoseSample {
  HealthGlucoseSample({
    required this.id,
    required DateTime time,
    required this.value,
    required this.unit,
    required this.sourceId,
    required this.sourceName,
    this.userEntered = false,
  }) : time = time.toUtc();

  /// The store's id of the sample (HealthKit UUID or Health Connect id).
  final String id;
  final DateTime time;
  final double value;
  final HealthGlucoseUnit unit;

  /// Bundle id or package name of the app that wrote the sample.
  final String sourceId;

  /// Display name of the app that wrote the sample.
  final String sourceName;

  /// True when a person typed the value in, such as a fingerstick.
  final bool userEntered;

  @override
  bool operator ==(Object other) =>
      other is HealthGlucoseSample &&
      other.id == id &&
      other.time == time &&
      other.value == value &&
      other.unit == unit &&
      other.sourceId == sourceId &&
      other.sourceName == sourceName &&
      other.userEntered == userEntered;

  @override
  int get hashCode =>
      Object.hash(id, time, value, unit, sourceId, sourceName, userEntered);

  @override
  String toString() =>
      'HealthGlucoseSample(${time.toIso8601String()}, $value ${unit.name}, '
      '$sourceId)';
}

/// The result of one glucose read.
@immutable
final class HealthGlucoseRead {
  const HealthGlucoseRead(this.samples, {this.permissionDenied = false});

  final List<HealthGlucoseSample> samples;

  /// True when the store said read access is not granted (Health Connect
  /// only; HealthKit never tells).
  final bool permissionDenied;
}

/// One steps, workout or sleep interval as the health store holds it.
@immutable
final class HealthActivityRecord {
  HealthActivityRecord({
    required this.id,
    required this.kind,
    required DateTime start,
    required DateTime end,
    required this.value,
    required this.sourceId,
    this.workoutType,
  }) : start = start.toUtc(),
       end = end.toUtc();

  final String id;
  final ActivitySampleKind kind;
  final DateTime start;
  final DateTime end;

  /// Steps for [ActivitySampleKind.steps]; ignored for the other kinds,
  /// whose value is their duration.
  final double value;
  final String sourceId;

  /// For workouts, the store's activity type name, such as `RUNNING` or
  /// `TRADITIONAL_STRENGTH_TRAINING`; null for the other kinds.
  final String? workoutType;

  @override
  bool operator ==(Object other) =>
      other is HealthActivityRecord &&
      other.workoutType == workoutType &&
      other.id == id &&
      other.kind == kind &&
      other.start == start &&
      other.end == end &&
      other.value == value &&
      other.sourceId == sourceId;

  @override
  int get hashCode =>
      Object.hash(id, kind, start, end, value, sourceId, workoutType);
}

/// The small surface of the `health` plugin that Steady uses. The real
/// implementation is `PluginHealthGateway`; tests use `FakeHealthGateway`.
///
/// Every method throws [SourceException] on failure, never a plugin type.
abstract interface class HealthGateway {
  HealthPlatform get platform;

  Future<HealthAvailability> availability();

  /// Shows the system permission sheet for glucose only; steps, workouts
  /// and sleep are asked for by their own switches in Settings. Returns
  /// false when the person declined or the sheet could not be shown. On
  /// iOS it returns true even when read access was declined, because
  /// HealthKit hides that.
  Future<bool> requestAccess();

  /// Shows one system permission sheet for everything Steady reads:
  /// glucose, steps, workouts and sleep ("Choose in Apple Health" the
  /// first time). Same answers as [requestAccess]; each kind's own request
  /// after it shows nothing for kinds already answered.
  Future<bool> requestReadAccess();

  /// Asks to read steps only, for the steps import. Same answers as
  /// [requestAccess].
  Future<bool> requestStepsAccess();

  /// Shows the system permission sheet for workouts only, for the workout
  /// import, which works with any glucose source. Same answers as
  /// [requestAccess].
  Future<bool> requestWorkoutAccess();

  /// Asks to read sleep only, for the sleep import. False when the sheet
  /// could not be shown or access was declined where the store says so.
  Future<bool> requestSleepAccess();

  /// Asks to save glucose (and read it, to skip what other apps saved),
  /// for the export switch in Settings. Same answers as [requestAccess].
  Future<bool> requestGlucoseWriteAccess();

  /// True or false where the store tells, null where it does not (reads
  /// on iOS).
  Future<bool?> hasGlucoseAccess();

  /// Saves each reading as one glucose sample in mg/dL, tagged with its
  /// [glucoseSyncId] so a reading saved again replaces its first sample
  /// instead of adding a second one. Throws [SourceException] when a
  /// sample could not be saved; the ones before it stay saved.
  Future<void> writeGlucose(List<GlucoseReading> readings);

  /// Glucose samples with `from <= time <= to`, in any order.
  Future<HealthGlucoseRead> readGlucose(DateTime from, DateTime to);

  /// The time of the oldest glucose sample, or null when there is none the
  /// app may read.
  Future<DateTime?> oldestGlucoseTime();

  /// Activity records of [kind] that start in `from <= start <= to`, in
  /// any order. For steps the store may return one record per interval it
  /// totalled, so overlapping writers are already merged.
  Future<List<HealthActivityRecord>> readActivity(
    ActivitySampleKind kind,
    DateTime from,
    DateTime to,
  );

  /// Whether Steady may save glucose: true or false where the store tells
  /// (Apple Health does for saving, though never for reading), null where
  /// it does not. False also before the save sheet was ever shown.
  Future<bool?> hasGlucoseWriteAccess();
}
