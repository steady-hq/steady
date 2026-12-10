import '../clock.dart';
import '../ports/repositories.dart';

/// How long readings are kept on the phone, of every source. Older
/// history comes from the health store when it is allowed.
const glucoseRetention = Duration(days: 365);

/// Deletes readings older than [keep] from the [GlucoseRepository].
///
/// [run] prunes on its first call (app start) and then at most once per
/// [every], so calling it on each resume costs nothing.
final class GlucoseRetention {
  GlucoseRetention({
    required this.readings,
    required this.clock,
    this.keep = glucoseRetention,
    this.every = const Duration(days: 1),
  });

  final GlucoseRepository readings;
  final Clock clock;
  final Duration keep;
  final Duration every;

  DateTime? _lastRun;
  Future<int?>? _running;

  /// Deletes what is older than [keep] when due. Returns how many readings
  /// were deleted, or null when it was not due.
  Future<int?> run() => _running ??= _run().whenComplete(() => _running = null);

  Future<int?> _run() async {
    final now = clock().toUtc();
    final last = _lastRun;
    if (last != null && now.difference(last) < every) return null;
    final deleted = await readings.deleteBefore(now.subtract(keep));
    _lastRun = now;
    return deleted;
  }
}
