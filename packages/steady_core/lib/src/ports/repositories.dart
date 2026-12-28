import '../model/activity_sample.dart';
import '../model/glucose_reading.dart';
import '../model/log_entry.dart';
import '../model/resolution.dart';
import '../model/settings.dart';
import '../model/snack.dart';
import '../model/source_id.dart';
import '../model/sync_state.dart';
import '../model/time_range.dart';
import '../model/workout.dart';
import '../series/glucose_series.dart';

/// Stored glucose readings. Every implementation passes
/// `glucoseRepositoryContract()`.
abstract interface class GlucoseRepository {
  /// Inserts readings, replacing any with the same source, kind and time.
  Future<void> upsert(List<GlucoseReading> readings);

  /// The resolved series (see [GlucoseSeries.resolve]) with
  /// `from <= time < to`. At a coarser [resolution] each bucket keeps its
  /// lowest and highest reading.
  Future<GlucoseSeries> range(
    DateTime from,
    DateTime to, {
    Resolution resolution = Resolution.full,
  });

  /// Every stored reading with `from <= time < to`, unresolved, oldest
  /// first. For diagnostics; screens use [range].
  Future<List<GlucoseReading>> raw(
    DateTime from,
    DateTime to, {
    SourceId? source,
  });

  /// The time span touched by each [upsert] that added or changed at least
  /// one reading. An upsert that changes nothing emits nothing.
  Stream<TimeRange> get changes;

  /// The newest reading of the resolved series.
  Future<GlucoseReading?> latest();

  /// The time of the oldest stored reading, or null when there is none.
  /// How far back a chart can scroll.
  Future<DateTime?> earliestTime();

  /// Deletes every reading with `time < cutoff`, of any source not in
  /// [except], and anything cached from them. Returns how many readings
  /// were deleted. Emits on [changes] when it deleted any. See
  /// `GlucoseRetention`.
  Future<int> deleteBefore(DateTime cutoff, {Set<SourceId> except = const {}});

  /// Deletes every reading from [source], and anything cached from them.
  /// Returns how many readings were deleted. Emits on [changes] when it
  /// deleted any. For a source that now reads someone else's glucose.
  Future<int> deleteSource(SourceId source);
}

/// Stored meals, activities and notes. Every implementation passes
/// `logRepositoryContract()`.
abstract interface class LogRepository {
  /// Inserts the entry, or replaces the one with the same id.
  Future<void> save(LogEntry entry);

  /// Removes the entry. Does nothing when the id is unknown.
  Future<void> delete(String id);

  Future<LogEntry?> byId(String id);

  /// Entries with `from <= time < to`, oldest first.
  Future<List<LogEntry>> range(DateTime from, DateTime to);

  /// Emits [range] for the window to every new listener, then again after
  /// each save or delete that changes the result.
  Stream<List<LogEntry>> watch(DateTime from, DateTime to);
}

/// Stored steps, workouts and sleep. Every implementation passes
/// `activityRepositoryContract()`.
abstract interface class ActivityRepository {
  /// Inserts samples, replacing any with the same kind and start.
  Future<void> upsert(List<ActivitySample> samples);

  /// Samples that overlap `from <= t < to`, ordered by start. With [kind],
  /// only that kind.
  Future<List<ActivitySample>> range(
    DateTime from,
    DateTime to, {
    ActivitySampleKind? kind,
  });

  /// The time span touched by each [upsert] that added or changed a sample.
  Stream<TimeRange> get changes;
}

/// The kinds of derived value kept in the [DerivedCache].
abstract final class DerivedKinds {
  /// Keyed by local day, `yyyy-MM-dd`.
  static const daySummary = 'day_summary';

  /// Keyed by meal entry id.
  static const mealResponse = 'meal_response';
}

/// A cache of computed results. Never the source of truth: it can be
/// dropped and rebuilt at any time. Every implementation passes
/// `derivedCacheContract()`.
///
/// Values are JSON maps so storage does not depend on the result types;
/// the metrics and meals modules own the encoding of their results.
abstract interface class DerivedCache {
  Future<Map<String, Object?>?> get(String kind, String key);

  /// Stores a value computed from the readings and logs inside [covers].
  Future<void> put(
    String kind,
    String key, {
    required TimeRange covers,
    required Map<String, Object?> value,
  });

  /// Drops every value whose `covers` overlaps [range].
  Future<void> invalidate(TimeRange range);

  Future<void> clear();
}

/// The person's settings. Every implementation passes
/// `settingsStoreContract()`.
abstract interface class SettingsStore {
  /// Defaults when nothing has been written yet.
  Future<AppSettings> read();

  Future<void> write(AppSettings settings);

  /// Emits the current settings to every new listener, then each change.
  Stream<AppSettings> watch();
}

/// Secrets such as the LibreLinkUp token or Bluetooth keys, kept in the
/// Keychain or Keystore.
abstract interface class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);

  /// Does nothing when the key is unknown.
  Future<void> delete(String key);
}

/// Sync progress per source.
abstract interface class SyncStateStore {
  Future<SyncState?> read(SourceId source);
  Future<void> write(SyncState state);
}

/// Which educational reads the person has opened, and when.
abstract interface class ReadProgressStore {
  /// Snack id to the time it was first opened.
  Future<Map<String, DateTime>> read();

  /// Records that the snack was opened at [at]. Keeps the first time when
  /// it was already recorded.
  Future<void> markRead(String snackId, DateTime at);

  /// Emits the current map to every new listener, then each change.
  Stream<Map<String, DateTime>> watch();
}

/// The bundled educational reads.
abstract interface class ContentRepository {
  /// Every snack, in a stable order.
  Future<List<Snack>> all();
  Future<Snack?> byId(String id);
  Future<List<Snack>> byTopic(String topic);
  Future<List<Snack>> byTrigger(String trigger);
}

/// Whether workouts are imported from the health store, and which were
/// handled. Every implementation passes `workoutImportStoreContract()`.
abstract interface class WorkoutImportStore {
  /// Import off and nothing handled when nothing has been written yet.
  Future<WorkoutImportState> read();

  Future<void> write(WorkoutImportState state);

  /// Emits the current state to every new listener, then each change.
  Stream<WorkoutImportState> watch();
}
