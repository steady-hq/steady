import 'package:meta/meta.dart';
import 'package:steady_core/steady_core.dart';

/// One glucose sample Steady saves, tagged so the health store keeps one
/// sample per reading however often it is saved.
///
/// [syncId] names the reading by its time, the same on every save; the
/// store replaces a sample with the same id when [syncVersion] is higher.
/// Apple Health keeps them as `HKMetadataKeySyncIdentifier` and
/// `HKMetadataKeySyncVersion`, Health Connect as `clientRecordId` and
/// `clientRecordVersion`.
@immutable
final class GlucoseSave {
  const GlucoseSave({
    required this.time,
    required this.mgdl,
    required this.syncId,
    required this.syncVersion,
  });

  final DateTime time;
  final double mgdl;
  final String syncId;
  final int syncVersion;

  /// What the `steady/health` channel sends to the phone.
  Map<String, Object> toMap() => {
    'time': time.millisecondsSinceEpoch,
    'mgdl': mgdl,
    'syncId': syncId,
    'syncVersion': syncVersion,
  };

  @override
  bool operator ==(Object other) =>
      other is GlucoseSave &&
      other.time == time &&
      other.mgdl == mgdl &&
      other.syncId == syncId &&
      other.syncVersion == syncVersion;

  @override
  int get hashCode => Object.hash(time, mgdl, syncId, syncVersion);

  @override
  String toString() => 'GlucoseSave($syncId, $mgdl mg/dL, v$syncVersion)';
}

/// Saves tagged glucose samples to the store, or throws
/// [SourceException]. On iOS this is the app's own `steady/health`
/// channel, because the health plugin saves no sync tags there.
typedef GlucoseSaver = Future<void> Function(List<GlucoseSave> saves);

/// Prefix of every [GlucoseSave.syncId], so a reader can tell Steady's
/// own samples apart even where the store does not say which app saved
/// them.
const steadyGlucoseSyncPrefix = 'steady-glucose-';

/// The id a reading keeps in the store: its time, so saving the same
/// reading again (a second run, a reinstall, a corrected value) replaces
/// the sample instead of adding one.
String glucoseSyncId(GlucoseReading r) =>
    '$steadyGlucoseSyncPrefix${r.time.millisecondsSinceEpoch}';

/// Tags [readings] for a save at [savedAt]. The version is the save time
/// in milliseconds, so each save is newer than any before it and replaces
/// it: the store ends with one sample per reading, holding the latest
/// value.
List<GlucoseSave> glucoseSaves(
  Iterable<GlucoseReading> readings,
  DateTime savedAt,
) => [
  for (final r in readings)
    GlucoseSave(
      time: r.time,
      mgdl: r.mgdl,
      syncId: glucoseSyncId(r),
      syncVersion: savedAt.millisecondsSinceEpoch,
    ),
];
