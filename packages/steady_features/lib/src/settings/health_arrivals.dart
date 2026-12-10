import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:meta/meta.dart';
import 'package:steady_core/steady_core.dart';

/// What has arrived from Apple Health (or Health Connect), for the
/// "From Apple Health" rows in Settings and the Insights footnote. Each
/// value is null when nothing of its kind arrived ("None yet"); Steady
/// cannot see whether reading it is allowed.
@immutable
final class HealthArrivals {
  const HealthArrivals({
    this.loaded = false,
    this.newestGlucose,
    this.lastSleep,
    this.lastWorkout,
    this.stepsToday,
    this.olderFromHealth = false,
  });

  /// False until the stores have answered once.
  final bool loaded;

  /// Time of the newest glucose reading from the health store
  /// ("Up to 4 Dec 2025").
  final DateTime? newestGlucose;

  /// The latest night of sleep ("Last night, 7 h 10 m").
  final SleepSession? lastSleep;

  /// The latest workout read from the health store ("Yesterday").
  final ActivityEntry? lastWorkout;

  /// Steps counted today, local time ("Today, 4,210").
  final int? stepsToday;

  /// True when the primary source's readings came with older ones from
  /// the health store ("LibreLinkUp · older from Apple Health"). False
  /// with no primary.
  final bool olderFromHealth;

  /// True when any of the four rows says "None yet".
  bool get anyMissing =>
      newestGlucose == null ||
      lastSleep == null ||
      lastWorkout == null ||
      stepsToday == null;

  @override
  bool operator ==(Object other) =>
      other is HealthArrivals &&
      other.loaded == loaded &&
      other.newestGlucose == newestGlucose &&
      other.lastSleep == lastSleep &&
      other.lastWorkout == lastWorkout &&
      other.stepsToday == stepsToday &&
      other.olderFromHealth == olderFromHealth;

  @override
  int get hashCode => Object.hash(
    loaded,
    newestGlucose,
    lastSleep,
    lastWorkout,
    stepsToday,
    olderFromHealth,
  );

  @override
  String toString() =>
      'HealthArrivals(glucose: $newestGlucose, sleep: $lastSleep, '
      'workout: ${lastWorkout?.time}, steps: $stepsToday, '
      'older: $olderFromHealth)';
}

/// Builds [HealthArrivals] from what the stores hold. [newestGlucose] is
/// the newest health-store reading's time; [sleep] and [steps] are
/// activity samples of those kinds; [log] is any log entries, of which
/// only workouts read from the health store count. Steps count for the
/// local day of [now].
HealthArrivals summarizeHealthArrivals({
  required DateTime now,
  DateTime? newestGlucose,
  Iterable<ActivitySample> sleep = const [],
  Iterable<LogEntry> log = const [],
  Iterable<ActivitySample> steps = const [],
  bool olderFromHealth = false,
}) {
  final nights = sleepSessions([
    for (final s in sleep)
      if (s.kind == ActivitySampleKind.sleep && !s.start.isAfter(now)) s,
  ]);

  ActivityEntry? workout;
  for (final e in log) {
    if (e is! ActivityEntry || e.origin != EntryOrigin.health) continue;
    if (e.time.isAfter(now)) continue;
    if (workout == null || e.time.isAfter(workout.time)) workout = e;
  }

  final local = now.toLocal();
  final dayStart = startOfDay(local);
  final dayEnd = DateTime(local.year, local.month, local.day + 1);
  int? total;
  for (final s in steps) {
    if (s.kind != ActivitySampleKind.steps) continue;
    if (s.start.isBefore(dayStart) || !s.start.isBefore(dayEnd)) continue;
    total = (total ?? 0) + s.value.round();
  }

  return HealthArrivals(
    loaded: true,
    newestGlucose: newestGlucose,
    lastSleep: nights.isEmpty ? null : nights.last,
    lastWorkout: workout,
    stepsToday: total,
    olderFromHealth: olderFromHealth,
  );
}

/// Keeps [HealthArrivals] up to date from the stored readings, activity
/// and log: no reads of the health store of its own. Refreshes after each
/// change to the readings, the activity or the log, and on [refresh] (e.g. on
/// resume).
final class HealthArrivalsCubit extends Cubit<HealthArrivals> {
  HealthArrivalsCubit({
    required this.readings,
    required this.activity,
    required this.logs,
    required this.settings,
    required this.clock,
    this.lookback = const Duration(days: 30),
  }) : super(const HealthArrivals()) {
    _subs
      ..add(readings.changes.listen((_) => unawaited(refresh())))
      ..add(activity.changes.listen((_) => unawaited(refresh())))
      // Imported workouts land in the log.
      ..add(
        logs
            .watch(clock().subtract(lookback), clock().add(_ahead))
            .skip(1)
            .listen((_) => unawaited(refresh())),
      );
    unawaited(refresh());
  }

  final GlucoseRepository readings;
  final ActivityRepository activity;
  final LogRepository logs;
  final SettingsStore settings;
  final Clock clock;

  /// How far back sleep and workouts are looked for.
  final Duration lookback;

  final _subs = <StreamSubscription<Object?>>[];

  /// How far past "now" log changes are watched, so the window stays
  /// current through a long session.
  static const _ahead = Duration(days: 2);

  /// How far back the newest health reading is looked for, step by step,
  /// so the usual case reads one day of readings.
  static const _glucoseWindows = [
    Duration(days: 1),
    Duration(days: 7),
    Duration(days: 30),
    glucoseRetention,
  ];

  Future<void> refresh() async {
    final now = clock();
    final until = now.add(GlucoseSync.clockSkew);
    final from = now.subtract(lookback);
    final s = await settings.read();
    final results = await Future.wait<Object?>([
      _newestHealth(now, until),
      _olderFromHealth(s.primarySource),
      activity.range(from, until, kind: ActivitySampleKind.sleep),
      logs.range(from, until),
      activity.range(
        startOfDay(now.toLocal()),
        until,
        kind: ActivitySampleKind.steps,
      ),
    ]);
    if (isClosed) return;
    emit(
      summarizeHealthArrivals(
        now: now,
        newestGlucose: results[0] as DateTime?,
        olderFromHealth: results[1]! as bool,
        sleep: results[2]! as List<ActivitySample>,
        log: results[3]! as List<LogEntry>,
        steps: results[4]! as List<ActivitySample>,
      ),
    );
  }

  Future<DateTime?> _newestHealth(DateTime now, DateTime until) async {
    for (final w in _glucoseWindows) {
      final got = await readings.raw(
        now.subtract(w),
        until,
        source: SourceId.health,
      );
      if (got.isNotEmpty) return got.last.time;
    }
    return null;
  }

  /// Whether the oldest stored readings came from the health store while
  /// a [primary] is in use: Apple Health brought the older history.
  Future<bool> _olderFromHealth(SourceId? primary) async {
    if (primary == null) return false;
    final earliest = await readings.earliestTime();
    if (earliest == null) return false;
    final first = await readings.raw(
      earliest,
      earliest.add(const Duration(seconds: 1)),
    );
    return first.any((r) => r.source == SourceId.health);
  }

  @override
  Future<void> close() async {
    for (final s in _subs) {
      await s.cancel();
    }
    return super.close();
  }
}
