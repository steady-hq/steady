import '../clock.dart';
import '../model/source_id.dart';
import '../ports/repositories.dart';

/// How long the readings of a glucose source are kept on the phone. Older
/// history comes from the health store when it is allowed: what was read
/// from there stays for as long as it goes back.
const glucoseRetention = Duration(days: 365);

/// Deletes readings older than [keep] from the [GlucoseRepository], except
/// those of the sources in [whole], which keep their whole history.
///
/// [run] prunes on its first call (app start) and then at most once per
/// [every], so calling it on each resume costs nothing.
final class GlucoseRetention {
  GlucoseRetention({
    required this.readings,
    required this.clock,
    this.keep = glucoseRetention,
    Set<SourceId>? whole,
    this.every = const Duration(days: 1),
  }) : whole = whole ?? {SourceId.health};

  final GlucoseRepository readings;
  final Clock clock;
  final Duration keep;

  /// Sources that keep their whole history here; the health store unless
  /// given.
  final Set<SourceId> whole;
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
    final deleted = await readings.deleteBefore(
      now.subtract(keep),
      except: whole,
    );
    _lastRun = now;
    return deleted;
  }
}
