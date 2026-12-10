import 'package:meta/meta.dart';
import 'package:steady_core/steady_core.dart';

import 'health_gateway.dart';

/// The lowest and highest mg/dL value taken as real. Anything outside is
/// almost always a unit mix-up (an mmol/L number stored as mg/dL) and is
/// dropped rather than drawn.
const double minPlausibleMgdl = 10;
const double maxPlausibleMgdl = 1000;

/// What happened to the samples of one read. Shown on the diagnostics
/// screen so a person can see why a value is missing.
@immutable
final class GlucoseMappingReport {
  const GlucoseMappingReport({
    this.received = 0,
    this.kept = 0,
    this.outsideWindow = 0,
    this.userEntered = 0,
    this.implausible = 0,
    this.unknownUnit = 0,
    this.duplicates = 0,
    this.own = 0,
    this.writers = const {},
  });

  /// Samples the store returned.
  final int received;

  /// Samples that became readings.
  final int kept;
  final int outsideWindow;

  /// Typed-in values, such as fingersticks, left out of the CGM curve.
  final int userEntered;

  /// Values outside [minPlausibleMgdl]..[maxPlausibleMgdl] after unit
  /// conversion.
  final int implausible;
  final int unknownUnit;

  /// Samples dropped because another sample had the same time.
  final int duplicates;

  /// Kept samples that Steady saved itself, read back.
  final int own;

  /// Display name of each app that wrote a kept reading, with its count.
  final Map<String, int> writers;

  Map<String, Object?> toJson() => {
    'received': received,
    'kept': kept,
    'outsideWindow': outsideWindow,
    'userEntered': userEntered,
    'implausible': implausible,
    'unknownUnit': unknownUnit,
    'duplicates': duplicates,
    'own': own,
    'writers': writers,
  };

  @override
  bool operator ==(Object other) =>
      other is GlucoseMappingReport &&
      other.received == received &&
      other.kept == kept &&
      other.outsideWindow == outsideWindow &&
      other.userEntered == userEntered &&
      other.implausible == implausible &&
      other.unknownUnit == unknownUnit &&
      other.duplicates == duplicates &&
      other.own == own &&
      _sameCounts(other.writers, writers);

  @override
  int get hashCode => Object.hash(
    received,
    kept,
    outsideWindow,
    userEntered,
    implausible,
    unknownUnit,
    duplicates,
    own,
    Object.hashAllUnordered(writers.entries.map((e) => (e.key, e.value))),
  );

  @override
  String toString() => 'GlucoseMappingReport(${toJson()})';
}

bool _sameCounts(Map<String, int> a, Map<String, int> b) =>
    a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

/// Readings mapped from one read, with the report of what was dropped.
@immutable
final class GlucoseMapping {
  const GlucoseMapping(this.readings, this.report);

  final List<GlucoseReading> readings;
  final GlucoseMappingReport report;
}

/// Converts a stored value to mg/dL, rounded to 0.1 so unit round trips
/// (Health Connect keeps mmol/L) do not leave float noise. Null for an
/// unknown unit.
double? toMgdl(double value, HealthGlucoseUnit unit) {
  final mgdl = switch (unit) {
    HealthGlucoseUnit.mgdl => value,
    HealthGlucoseUnit.mmol => value * GlucoseUnit.mgdlPerMmol,
    HealthGlucoseUnit.other => null,
  };
  if (mgdl == null) return null;
  return (mgdl * 10).roundToDouble() / 10;
}

/// Maps health-store samples to readings of [source] with
/// `from <= time < to`, oldest first, one per time.
///
/// Every reading is [ReadingKind.history]: health stores hold the sensor
/// app's regular record, not minute values. Typed-in values are left out
/// unless [includeUserEntered]. When two samples share a time (two apps,
/// or one app writing twice) the one whose writer id, then sample id,
/// sorts first wins, so the choice is the same for any window.
///
/// Samples written by one of [ownWriters] (Steady's own saves) are read
/// back like any other, as [source], and counted in
/// [GlucoseMappingReport.own]; another app's sample at the same time wins
/// over them. They only show where Steady has nothing stored itself
/// (after the retention cut or a reinstall): everywhere else the primary
/// source outranks [SourceId.health] in [GlucoseSeries.resolve].
GlucoseMapping mapGlucoseSamples(
  Iterable<HealthGlucoseSample> samples, {
  required DateTime from,
  required DateTime to,
  SourceId source = SourceId.health,
  bool includeUserEntered = false,
  Set<String> ownWriters = const {steadyAppId},
}) {
  final fromUtc = from.toUtc();
  final toUtc = to.toUtc();
  var received = 0;
  var outsideWindow = 0;
  var userEntered = 0;
  var implausible = 0;
  var unknownUnit = 0;
  var duplicates = 0;
  var own = 0;
  final best = <int, (HealthGlucoseSample, double)>{};

  for (final s in samples) {
    received++;
    if (s.time.isBefore(fromUtc) || !s.time.isBefore(toUtc)) {
      outsideWindow++;
      continue;
    }
    if (s.userEntered && !includeUserEntered) {
      userEntered++;
      continue;
    }
    final mgdl = toMgdl(s.value, s.unit);
    if (mgdl == null) {
      unknownUnit++;
      continue;
    }
    if (!mgdl.isFinite || mgdl < minPlausibleMgdl || mgdl > maxPlausibleMgdl) {
      implausible++;
      continue;
    }
    final key = s.time.millisecondsSinceEpoch;
    final existing = best[key];
    if (existing != null) {
      duplicates++;
      if (_compare(existing.$1, s, ownWriters) <= 0) continue;
    }
    best[key] = (s, mgdl);
  }

  final keys = best.keys.toList()..sort();
  final writers = <String, int>{};
  final readings = <GlucoseReading>[
    for (final k in keys)
      GlucoseReading(time: best[k]!.$1.time, mgdl: best[k]!.$2, source: source),
  ];
  for (final k in keys) {
    if (ownWriters.contains(best[k]!.$1.sourceId)) own++;
    final name = _writerName(best[k]!.$1);
    writers[name] = (writers[name] ?? 0) + 1;
  }

  return GlucoseMapping(
    readings,
    GlucoseMappingReport(
      received: received,
      kept: readings.length,
      outsideWindow: outsideWindow,
      userEntered: userEntered,
      implausible: implausible,
      unknownUnit: unknownUnit,
      duplicates: duplicates,
      own: own,
      writers: writers,
    ),
  );
}

int _compare(
  HealthGlucoseSample a,
  HealthGlucoseSample b,
  Set<String> ownWriters,
) {
  final aOwn = ownWriters.contains(a.sourceId);
  if (aOwn != ownWriters.contains(b.sourceId)) return aOwn ? 1 : -1;
  final bySource = a.sourceId.compareTo(b.sourceId);
  return bySource != 0 ? bySource : a.id.compareTo(b.id);
}

String _writerName(HealthGlucoseSample s) =>
    s.sourceName.isNotEmpty ? s.sourceName : s.sourceId;
