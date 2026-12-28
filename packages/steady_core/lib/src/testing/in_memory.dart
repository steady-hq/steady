import 'dart:async';

import '../model/activity_sample.dart';
import '../model/glance_snapshot.dart';
import '../model/glucose_reading.dart';
import '../model/log_entry.dart';
import '../model/resolution.dart';
import '../model/settings.dart';
import '../model/snack.dart';
import '../model/source_id.dart';
import '../model/sync_state.dart';
import '../model/time_range.dart';
import '../model/workout.dart';
import '../ports/glance_publisher.dart';
import '../ports/live_activity_host.dart';
import '../ports/repositories.dart';
import '../series/glucose_series.dart';
import '../util/latest.dart';

final class InMemoryGlucoseRepository implements GlucoseRepository {
  InMemoryGlucoseRepository({
    Iterable<GlucoseReading> readings = const [],
    this.priority = SourceId.defaultPriority,
  }) {
    for (final r in readings) {
      _store[_key(r)] = r;
    }
  }

  final List<SourceId> priority;
  final _store = <(SourceId, ReadingKind, int), GlucoseReading>{};
  final _changes = StreamController<TimeRange>.broadcast();
  GlucoseSeries? _resolved;

  static (SourceId, ReadingKind, int) _key(GlucoseReading r) =>
      (r.source, r.kind, r.time.millisecondsSinceEpoch);

  GlucoseSeries get _series =>
      _resolved ??= GlucoseSeries.resolve(_store.values, priority: priority);

  @override
  Future<void> upsert(List<GlucoseReading> readings) async {
    final changed = <DateTime>[];
    for (final r in readings) {
      final key = _key(r);
      if (_store[key] != r) {
        _store[key] = r;
        changed.add(r.time);
      }
    }
    if (changed.isEmpty) return;
    _resolved = null;
    _changes.add(TimeRange.covering(changed));
  }

  @override
  Future<GlucoseSeries> range(
    DateTime from,
    DateTime to, {
    Resolution resolution = Resolution.full,
  }) async {
    final window = _series.window(from, to);
    final bucket = resolution.bucket;
    return bucket == null ? window : window.resample(bucket);
  }

  @override
  Future<List<GlucoseReading>> raw(
    DateTime from,
    DateTime to, {
    SourceId? source,
  }) async {
    final out = [
      for (final r in _store.values)
        if (!r.time.isBefore(from) &&
            r.time.isBefore(to) &&
            (source == null || r.source == source))
          r,
    ];
    out.sort((a, b) {
      var c = a.time.compareTo(b.time);
      if (c == 0) c = a.source.compareTo(b.source);
      return c != 0 ? c : a.kind.index.compareTo(b.kind.index);
    });
    return out;
  }

  @override
  Stream<TimeRange> get changes => _changes.stream;

  @override
  Future<GlucoseReading?> latest() async => _series.latest;

  @override
  Future<DateTime?> earliestTime() async => _series.first?.time;

  @override
  Future<int> deleteBefore(
    DateTime cutoff, {
    Set<SourceId> except = const {},
  }) async {
    final gone = [
      for (final r in _store.values)
        if (r.time.isBefore(cutoff) && !except.contains(r.source)) r,
    ];
    if (gone.isEmpty) return 0;
    for (final r in gone) {
      _store.remove(_key(r));
    }
    _resolved = null;
    _changes.add(TimeRange.covering([for (final r in gone) r.time]));
    return gone.length;
  }

  @override
  Future<int> deleteSource(SourceId source) async {
    final gone = [
      for (final r in _store.values)
        if (r.source == source) r,
    ];
    if (gone.isEmpty) return 0;
    for (final r in gone) {
      _store.remove(_key(r));
    }
    _resolved = null;
    _changes.add(TimeRange.covering([for (final r in gone) r.time]));
    return gone.length;
  }
}

final class InMemoryLogRepository implements LogRepository {
  InMemoryLogRepository({Iterable<LogEntry> entries = const []}) {
    for (final e in entries) {
      _store[e.id] = e;
    }
  }

  final _store = <String, LogEntry>{};
  final _changed = StreamController<void>.broadcast(sync: true);

  List<LogEntry> _range(DateTime from, DateTime to) {
    final out = [
      for (final e in _store.values)
        if (!e.time.isBefore(from) && e.time.isBefore(to)) e,
    ];
    out.sort((a, b) {
      final c = a.time.compareTo(b.time);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
    return out;
  }

  @override
  Future<void> save(LogEntry entry) async {
    if (_store[entry.id] == entry) return;
    _store[entry.id] = entry;
    _changed.add(null);
  }

  @override
  Future<void> delete(String id) async {
    if (_store.remove(id) != null) _changed.add(null);
  }

  @override
  Future<LogEntry?> byId(String id) async => _store[id];

  @override
  Future<List<LogEntry>> range(DateTime from, DateTime to) async =>
      _range(from, to);

  @override
  Stream<List<LogEntry>> watch(DateTime from, DateTime to) =>
      Stream<List<LogEntry>>.multi((listener) {
        var last = _range(from, to);
        listener.add(last);
        final sub = _changed.stream.listen((_) {
          final next = _range(from, to);
          if (_same(last, next)) return;
          last = next;
          listener.add(next);
        });
        listener.onCancel = sub.cancel;
      });

  static bool _same(List<LogEntry> a, List<LogEntry> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

final class InMemoryActivityRepository implements ActivityRepository {
  InMemoryActivityRepository({Iterable<ActivitySample> samples = const []}) {
    for (final s in samples) {
      _store[_key(s)] = s;
    }
  }

  final _store = <(ActivitySampleKind, int), ActivitySample>{};
  final _changes = StreamController<TimeRange>.broadcast();

  static (ActivitySampleKind, int) _key(ActivitySample s) =>
      (s.kind, s.start.millisecondsSinceEpoch);

  @override
  Future<void> upsert(List<ActivitySample> samples) async {
    TimeRange? touched;
    for (final s in samples) {
      final key = _key(s);
      if (_store[key] == s) continue;
      _store[key] = s;
      final end = s.end.isAfter(s.start)
          ? s.end
          : s.start.add(const Duration(milliseconds: 1));
      final span = TimeRange(s.start, end);
      touched = touched == null ? span : touched.union(span);
    }
    if (touched != null) _changes.add(touched);
  }

  @override
  Future<List<ActivitySample>> range(
    DateTime from,
    DateTime to, {
    ActivitySampleKind? kind,
  }) async {
    final out = [
      for (final s in _store.values)
        if ((kind == null || s.kind == kind) &&
            s.start.isBefore(to) &&
            (s.end.isAfter(from) || !s.start.isBefore(from)))
          s,
    ];
    out.sort((a, b) {
      final c = a.start.compareTo(b.start);
      return c != 0 ? c : a.kind.index.compareTo(b.kind.index);
    });
    return out;
  }

  @override
  Stream<TimeRange> get changes => _changes.stream;
}

final class InMemoryDerivedCache implements DerivedCache {
  final _store = <(String, String), (TimeRange, Map<String, Object?>)>{};

  int get length => _store.length;

  @override
  Future<Map<String, Object?>?> get(String kind, String key) async =>
      _store[(kind, key)]?.$2;

  @override
  Future<void> put(
    String kind,
    String key, {
    required TimeRange covers,
    required Map<String, Object?> value,
  }) async {
    _store[(kind, key)] = (covers, Map.unmodifiable(value));
  }

  @override
  Future<void> invalidate(TimeRange range) async {
    _store.removeWhere((_, entry) => entry.$1.overlaps(range));
  }

  @override
  Future<void> clear() async => _store.clear();
}

final class InMemorySettingsStore implements SettingsStore {
  InMemorySettingsStore([AppSettings initial = const AppSettings()])
    : _settings = Latest(initial);

  final Latest<AppSettings> _settings;

  @override
  Future<AppSettings> read() async => _settings.value;

  @override
  Future<void> write(AppSettings settings) async => _settings.value = settings;

  @override
  Stream<AppSettings> watch() => _settings.stream;
}

final class InMemoryReadProgressStore implements ReadProgressStore {
  InMemoryReadProgressStore([Map<String, DateTime> initial = const {}])
    : _read = Latest(Map.unmodifiable(initial));

  final Latest<Map<String, DateTime>> _read;

  @override
  Future<Map<String, DateTime>> read() async => _read.value;

  @override
  Future<void> markRead(String snackId, DateTime at) async {
    if (_read.value.containsKey(snackId)) return;
    _read.value = Map.unmodifiable({..._read.value, snackId: at.toUtc()});
  }

  @override
  Stream<Map<String, DateTime>> watch() => _read.stream;
}

final class InMemorySecretStore implements SecretStore {
  InMemorySecretStore([Map<String, String> initial = const {}])
    : values = {...initial};

  final Map<String, String> values;

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

final class InMemorySyncStateStore implements SyncStateStore {
  final _store = <SourceId, SyncState>{};

  @override
  Future<SyncState?> read(SourceId source) async => _store[source];

  @override
  Future<void> write(SyncState state) async => _store[state.source] = state;
}

final class InMemoryContentRepository implements ContentRepository {
  InMemoryContentRepository([Iterable<Snack> snacks = const []])
    : _snacks = List.unmodifiable(snacks);

  final List<Snack> _snacks;

  @override
  Future<List<Snack>> all() async => _snacks;

  @override
  Future<Snack?> byId(String id) async {
    for (final s in _snacks) {
      if (s.id == id) return s;
    }
    return null;
  }

  @override
  Future<List<Snack>> byTopic(String topic) async => [
    for (final s in _snacks)
      if (s.topics.contains(topic)) s,
  ];

  @override
  Future<List<Snack>> byTrigger(String trigger) async => [
    for (final s in _snacks)
      if (s.triggers.contains(trigger)) s,
  ];
}

/// A [GlancePublisher] that keeps what was published, for assertions.
final class RecordingGlancePublisher implements GlancePublisher {
  final published = <GlanceSnapshot>[];

  /// The `redraw` of each publish, in the same order as [published].
  final redraws = <bool>[];

  @override
  Future<void> publish(GlanceSnapshot snapshot, {bool redraw = true}) async {
    published.add(snapshot);
    redraws.add(redraw);
  }
}

/// A [LiveActivityHost] that records what it was asked to do.
final class RecordingLiveActivityHost implements LiveActivityHost {
  RecordingLiveActivityHost({this.supported = LiveActivitySupport.available});

  LiveActivitySupport supported;

  /// Every call in order: `show <value>` or `end`.
  final calls = <String>[];

  /// The snapshot the view shows now, or null when it is not running.
  GlanceSnapshot? showing;

  /// When set, [show] throws it (the system refused to start the view).
  Object? showError;

  @override
  Future<LiveActivitySupport> support() async => supported;

  @override
  Future<String?> show(GlanceSnapshot snapshot) async {
    final error = showError;
    if (error != null) throw error;
    calls.add('show ${snapshot.valueText}');
    final started = showing == null;
    showing = snapshot;
    return started ? 'started' : 'updated';
  }

  @override
  Future<void> end() async {
    calls.add('end');
    showing = null;
  }
}

final class InMemoryWorkoutImportStore implements WorkoutImportStore {
  InMemoryWorkoutImportStore([WorkoutImportState? initial])
    : _latest = Latest(initial ?? WorkoutImportState());

  final Latest<WorkoutImportState> _latest;

  @override
  Future<WorkoutImportState> read() async => _latest.value;

  @override
  Future<void> write(WorkoutImportState state) async => _latest.value = state;

  @override
  Stream<WorkoutImportState> watch() => _latest.stream;
}
