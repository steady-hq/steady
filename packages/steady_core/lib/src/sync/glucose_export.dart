import 'dart:async';

import 'package:meta/meta.dart';

import '../clock.dart';
import '../model/glucose_reading.dart';
import '../model/source_id.dart';
import '../model/workout.dart';
import '../ports/glucose_export_target.dart';
import '../ports/repositories.dart';

/// Sources whose readings are never saved to a health store: the store
/// itself (that would copy its own samples back into it) and the sample
/// data.
const notExported = [SourceId.health, SourceId.demo];

/// Whether readings from [source] can be saved to a health store.
bool isExportable(SourceId? source) =>
    source != null && !notExported.contains(source);

/// The key a saved reading has in [WorkoutImportState.handled].
String exportKey(GlucoseReading r) => r.time.toUtc().toIso8601String();

/// Picks the readings to save to a health store.
///
/// * Only [ReadingKind.history] readings are saved: one every five
///   minutes, like the sensor apps write. Minute values are not.
/// * A reading already saved (its [exportKey] is in [saved]) is skipped.
/// * A reading within [sameReading] of a sample another app saved
///   ([others]) is skipped, so the store does not get it twice. The
///   tolerance covers sensor apps whose clock for the same record sits a
///   few seconds off Steady's.
/// * Of two readings within [sameReading] of each other, the first is
///   kept.
///
/// Returns the readings to save, oldest first.
List<GlucoseReading> planGlucoseExport({
  required Iterable<GlucoseReading> readings,
  Iterable<DateTime> others = const [],
  Set<String> saved = const {},
  Duration sameReading = const Duration(seconds: 150),
}) {
  final taken = [for (final t in others) t.toUtc()]..sort();
  final candidates = [
    for (final r in readings)
      if (r.kind == ReadingKind.history && !saved.contains(exportKey(r))) r,
  ]..sort((a, b) => a.time.compareTo(b.time));

  bool near(DateTime t) {
    // Binary search for the first sample at or after t - sameReading.
    var lo = 0, hi = taken.length;
    final from = t.subtract(sameReading);
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (taken[mid].isBefore(from)) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo < taken.length && taken[lo].difference(t).abs() < sameReading;
  }

  final out = <GlucoseReading>[];
  for (final r in candidates) {
    if (near(r.time)) continue;
    if (out.isNotEmpty && r.time.difference(out.last.time) < sameReading) {
      continue;
    }
    out.add(r);
  }
  return out;
}

/// What one [GlucoseExporter.run] did.
@immutable
final class GlucoseExportResult {
  const GlucoseExportResult({this.saved = 0, this.skipped = false, this.error});

  /// Readings saved to the store.
  final int saved;

  /// True when nothing was asked of the store: export is off, or the
  /// active source is turned off or not one that is exported.
  final bool skipped;

  /// Set when the store failed. What was saved before stays saved.
  final Object? error;

  bool get ok => error == null;
}

/// Saves the active source's readings to a health store while its switch
/// in Settings is on, so other apps can use them.
///
/// Each [run] looks at the stored readings of the last [overlap] (or
/// [backfill] on the first run), skips what
/// was saved before or another app already saved (see
/// [planGlucoseExport]) and saves the rest in [batch]-sized pieces,
/// remembering each piece as it lands, so an interrupted run resumes.
///
/// The switch and the saved readings are kept in a [WorkoutImportStore]:
/// `handled` maps each saved reading's [exportKey] to its time, and
/// `lastRun` is when the last run finished without error. Keys older than
/// [backfill] are dropped, since a run never looks that far back again.
///
/// Readings from [notExported] sources are never saved, so Steady never
/// copies the store's own samples back into it.
final class GlucoseExporter {
  GlucoseExporter({
    required this.target,
    required this.readings,
    required this.settings,
    required this.store,
    required this.clock,
    this.backfill = const Duration(days: 14),
    this.overlap = const Duration(days: 1),
    this.batch = 200,
  });

  final GlucoseExportTarget target;
  final GlucoseRepository readings;
  final SettingsStore settings;
  final WorkoutImportStore store;
  final Clock clock;
  final Duration backfill;
  final Duration overlap;
  final int batch;

  Future<GlucoseExportResult>? _running;
  var _again = false;
  StreamSubscription<Object?>? _changes;

  /// Asks for access and, when given, turns export on and runs it.
  /// Returns that run's result, or null when access was declined.
  Future<GlucoseExportResult?> enable() async {
    final granted = await target.requestAccess();
    if (!granted) return null;
    final s = await store.read();
    await store.write(s.copyWith(enabled: true));
    return run();
  }

  /// Turns export off. Readings saved so far stay in the store.
  Future<void> disable() async {
    final s = await store.read();
    await store.write(s.copyWith(enabled: false));
  }

  /// Saves new readings when export is on. One run at a time: a call while
  /// one runs gets that run's result, and one more run follows it, so
  /// readings stored meanwhile are not left waiting.
  Future<GlucoseExportResult> run() {
    final running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    return _running = _run().whenComplete(() {
      _running = null;
      if (_again) {
        _again = false;
        unawaited(run());
      }
    });
  }

  /// Runs after every change to the stored readings until [stop].
  void start() {
    _changes ??= readings.changes.listen((_) => unawaited(run()));
  }

  Future<void> stop() async {
    await _changes?.cancel();
    _changes = null;
    await _running;
  }

  Future<GlucoseExportResult> _run() async {
    final state = await store.read();
    if (!state.enabled) return const GlucoseExportResult(skipped: true);
    final current = await settings.read();
    final active = current.activeSource;
    if (!isExportable(active) || !current.activeSourceOn) {
      return const GlucoseExportResult(skipped: true);
    }
    final now = clock().toUtc();
    final earliest = now.subtract(backfill);
    final last = state.lastRun;
    var from = last == null ? earliest : last.subtract(overlap);
    if (from.isBefore(earliest)) from = earliest;
    // Sources may be a few minutes ahead of the phone's clock.
    final to = now.add(const Duration(minutes: 5));

    final saved = <String, DateTime>{
      for (final e in state.handled.entries)
        if (!e.value.isBefore(earliest)) e.key: e.value,
    };
    var count = 0;
    try {
      final stored = await readings.raw(from, to, source: active);
      final others = await target.othersSamples(
        from.subtract(const Duration(minutes: 5)),
        to,
      );
      final plan = planGlucoseExport(
        readings: stored,
        others: others,
        saved: saved.keys.toSet(),
      );
      for (var i = 0; i < plan.length; i += batch) {
        final piece = plan.sublist(
          i,
          i + batch < plan.length ? i + batch : plan.length,
        );
        await target.write(piece);
        count += piece.length;
        for (final r in piece) {
          saved[exportKey(r)] = r.time;
        }
        await _save(saved: saved);
      }
      await _save(saved: saved, lastRun: now);
      return GlucoseExportResult(saved: count);
    } on Object catch (e) {
      await _save(saved: saved);
      return GlucoseExportResult(saved: count, error: e);
    }
  }

  /// Writes [saved] (and [lastRun]) over the latest state, keeping the
  /// switch as the person last set it.
  Future<void> _save({
    required Map<String, DateTime> saved,
    DateTime? lastRun,
  }) async {
    final latest = await store.read();
    await store.write(
      WorkoutImportState(
        enabled: latest.enabled,
        lastRun: lastRun ?? latest.lastRun,
        handled: saved,
      ),
    );
  }
}
