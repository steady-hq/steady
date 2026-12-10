import 'package:steady_core/steady_core.dart';

import 'health_gateway.dart';

/// Saves glucose readings to Apple Health or Health Connect, for the
/// export switch in Settings.
final class HealthGlucoseExportTarget implements GlucoseExportTarget {
  HealthGlucoseExportTarget({required this.gateway});

  final HealthGateway gateway;

  @override
  String get name => gateway.platform.label;

  @override
  Future<bool> requestAccess() => gateway.requestGlucoseWriteAccess();

  /// Times of samples written by other apps, typed-in values included
  /// (a value someone typed is in the store all the same). Empty when the
  /// store says reading is off; Apple Health just returns nothing then.
  @override
  Future<List<DateTime>> othersSamples(DateTime from, DateTime to) async {
    final read = await gateway.readGlucose(from, to);
    if (read.permissionDenied) return const [];
    return [
      for (final s in read.samples)
        if (s.sourceId != steadyAppId) s.time,
    ];
  }

  @override
  Future<bool?> canWrite() => gateway.hasGlucoseWriteAccess();

  @override
  Future<void> write(List<GlucoseReading> readings) =>
      gateway.writeGlucose(readings);
}
