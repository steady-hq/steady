import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:steady_core/steady_core.dart';

import 'database.dart';

/// [ActivityRepository] over the `activity_samples` table.
final class SqlActivityRepository implements ActivityRepository {
  SqlActivityRepository(this._db);

  final SteadyDatabase _db;
  final _changes = StreamController<TimeRange>.broadcast();

  @override
  Stream<TimeRange> get changes => _changes.stream;

  @override
  Future<void> upsert(List<ActivitySample> samples) async {
    if (samples.isEmpty) return;
    final incoming = <(String, int), ActivitySample>{};
    var minUs = encodeTime(samples.first.start), maxUs = minUs;
    for (final s in samples) {
      final us = encodeTime(s.start);
      incoming[(s.kind.name, us)] = s;
      if (us < minUs) minUs = us;
      if (us > maxUs) maxUs = us;
    }

    final touched = await _db.transaction(() async {
      final rows = await _db
          .customSelect(
            'SELECT kind, start, "end", value FROM activity_samples '
            'WHERE start >= ? AND start <= ?',
            variables: [Variable(minUs), Variable(maxUs)],
          )
          .get();
      final existing = {
        for (final row in rows)
          (row.read<String>('kind'), row.read<int>('start')): _decode(row),
      };
      final toWrite = [
        for (final MapEntry(:key, :value) in incoming.entries)
          if (existing[key] != value) value,
      ];
      if (toWrite.isEmpty) return null;
      await _db.batch((b) {
        for (final s in toWrite) {
          b.customStatement(
            'INSERT OR REPLACE INTO activity_samples (kind, start, "end", value) '
            'VALUES (?, ?, ?, ?)',
            [s.kind.name, encodeTime(s.start), encodeTime(s.end), s.value],
          );
        }
      });
      TimeRange? span;
      for (final s in toWrite) {
        final end = s.end.isAfter(s.start)
            ? s.end
            : s.start.add(const Duration(microseconds: 1));
        final r = TimeRange(s.start, end);
        span = span == null ? r : span.union(r);
      }
      return span;
    });
    if (touched != null) _changes.add(touched);
  }

  @override
  Future<List<ActivitySample>> range(
    DateTime from,
    DateTime to, {
    ActivitySampleKind? kind,
  }) async {
    final f = encodeTime(from.toUtc()), t = encodeTime(to.toUtc());
    final rows = await _db
        .customSelect(
          'SELECT kind, start, "end", value FROM activity_samples '
          'WHERE start < ? AND ("end" > ? OR start >= ?)'
          '${kind == null ? '' : ' AND kind = ?'} '
          'ORDER BY start, kind',
          variables: [
            Variable(t),
            Variable(f),
            Variable(f),
            if (kind != null) Variable(kind.name),
          ],
        )
        .get();
    return [for (final row in rows) _decode(row)];
  }

  Future<void> close() => _changes.close();

  static ActivitySample _decode(QueryRow row) => ActivitySample(
    start: decodeTime(row.read<int>('start')),
    end: decodeTime(row.read<int>('end')),
    kind: ActivitySampleKind.values.byName(row.read<String>('kind')),
    value: row.read<double>('value'),
  );
}

/// [DerivedCache] over the `derived_cache` table; values are stored as
/// JSON text.
final class SqlDerivedCache implements DerivedCache {
  SqlDerivedCache(this._db);

  final SteadyDatabase _db;

  @override
  Future<Map<String, Object?>?> get(String kind, String key) async {
    final row = await _db
        .customSelect(
          'SELECT value FROM derived_cache WHERE kind = ? AND key = ?',
          variables: [Variable(kind), Variable(key)],
        )
        .getSingleOrNull();
    if (row == null) return null;
    return (jsonDecode(row.read<String>('value')) as Map<String, Object?>);
  }

  @override
  Future<void> put(
    String kind,
    String key, {
    required TimeRange covers,
    required Map<String, Object?> value,
  }) => _db.customStatement(
    'INSERT OR REPLACE INTO derived_cache '
    '(kind, key, covers_start, covers_end, value) VALUES (?, ?, ?, ?, ?)',
    [
      kind,
      key,
      encodeTime(covers.start),
      encodeTime(covers.end),
      jsonEncode(value),
    ],
  );

  @override
  Future<void> invalidate(TimeRange range) => _db.customStatement(
    'DELETE FROM derived_cache WHERE covers_start < ? AND ? < covers_end',
    [encodeTime(range.end), encodeTime(range.start)],
  );

  @override
  Future<void> clear() => _db.customStatement('DELETE FROM derived_cache');
}

/// [SettingsStore] over the `settings` key-value table. The settings are
/// one JSON row; unknown or missing fields fall back to the defaults, so
/// adding a setting needs no migration.
final class SqlSettingsStore implements SettingsStore {
  SqlSettingsStore._(this._db, AppSettings initial) : _latest = Latest(initial);

  /// Loads the stored settings, so [watch] can emit them at once.
  static Future<SqlSettingsStore> open(SteadyDatabase db) async {
    final row = await db
        .customSelect(
          'SELECT value FROM settings WHERE key = ?',
          variables: [Variable(_key)],
        )
        .getSingleOrNull();
    final settings = row == null
        ? const AppSettings()
        : decodeSettings(
            jsonDecode(row.read<String>('value')) as Map<String, Object?>,
          );
    return SqlSettingsStore._(db, settings);
  }

  static const _key = 'app';

  final SteadyDatabase _db;
  final Latest<AppSettings> _latest;

  @override
  Future<AppSettings> read() async => _latest.value;

  @override
  Future<void> write(AppSettings settings) async {
    await _db.customStatement(
      'INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?)',
      [_key, jsonEncode(encodeSettings(settings))],
    );
    _latest.value = settings;
  }

  @override
  Stream<AppSettings> watch() => _latest.stream;

  Future<void> close() => _latest.close();

  static Map<String, Object?> encodeSettings(AppSettings s) => {
    'unit': s.unit.name,
    'targetLow': s.targetRange.low,
    'targetHigh': s.targetRange.high,
    'targetVeryLow': s.targetRange.veryLow,
    'targetVeryHigh': s.targetRange.veryHigh,
    'rangePreset': s.rangePreset.name,
    'activeSource': s.activeSource?.value,
    'activeSourceOn': s.activeSourceOn,
    'disclaimerAccepted': s.disclaimerAccepted,
    'onboardingComplete': s.onboardingComplete,
    'chartHintSeen': s.chartHintSeen,
    'liveActivity': s.liveActivity,
    'onlineReads': s.onlineReads,
    'reportName': s.reportName,
  };

  static AppSettings decodeSettings(Map<String, Object?> json) {
    const d = AppSettings();
    final unit = json['unit'];
    final source = json['activeSource'];
    final (preset, range) = _decodeRange(json);
    return AppSettings(
      unit: GlucoseUnit.values.asNameMap()[unit] ?? d.unit,
      targetRange: range,
      rangePreset: preset,
      activeSource: source is String ? SourceId(source) : null,
      activeSourceOn: json['activeSourceOn'] as bool? ?? d.activeSourceOn,
      disclaimerAccepted:
          json['disclaimerAccepted'] as bool? ?? d.disclaimerAccepted,
      onboardingComplete:
          json['onboardingComplete'] as bool? ?? d.onboardingComplete,
      chartHintSeen: json['chartHintSeen'] as bool? ?? d.chartHintSeen,
      liveActivity: json['liveActivity'] as bool? ?? d.liveActivity,
      onlineReads: json['onlineReads'] as bool? ?? d.onlineReads,
      reportName: json['reportName'] as String? ?? d.reportName,
    );
  }
}

/// [SyncStateStore] over the `sync_state` table.
final class SqlSyncStateStore implements SyncStateStore {
  SqlSyncStateStore(this._db);

  final SteadyDatabase _db;

  @override
  Future<SyncState?> read(SourceId source) async {
    final row = await _db
        .customSelect(
          'SELECT cursor, last_success, last_error FROM sync_state '
          'WHERE source = ?',
          variables: [Variable(source.value)],
        )
        .getSingleOrNull();
    if (row == null) return null;
    return SyncState(
      source: source,
      cursor: decodeTimeOrNull(row.readNullable<int>('cursor')),
      lastSuccess: decodeTimeOrNull(row.readNullable<int>('last_success')),
      lastError: row.readNullable<String>('last_error'),
    );
  }

  @override
  Future<void> write(SyncState state) => _db.customStatement(
    'INSERT OR REPLACE INTO sync_state '
    '(source, cursor, last_success, last_error) VALUES (?, ?, ?, ?)',
    [
      state.source.value,
      state.cursor == null ? null : encodeTime(state.cursor!),
      state.lastSuccess == null ? null : encodeTime(state.lastSuccess!),
      state.lastError,
    ],
  );
}

/// [ReadProgressStore] kept as one JSON row of the `settings` table.
final class SqlReadProgressStore implements ReadProgressStore {
  SqlReadProgressStore._(this._db, Map<String, DateTime> initial)
    : _latest = Latest(Map.unmodifiable(initial));

  /// Loads what is stored, so [watch] can emit it at once.
  static Future<SqlReadProgressStore> open(SteadyDatabase db) async {
    final row = await db
        .customSelect(
          'SELECT value FROM settings WHERE key = ?',
          variables: [Variable(_key)],
        )
        .getSingleOrNull();
    final read = <String, DateTime>{};
    if (row != null) {
      final json = jsonDecode(row.read<String>('value'));
      if (json is Map<String, Object?>) {
        json.forEach((id, ms) {
          if (ms is int) {
            read[id] = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
          }
        });
      }
    }
    return SqlReadProgressStore._(db, read);
  }

  static const _key = 'reads';

  final SteadyDatabase _db;
  final Latest<Map<String, DateTime>> _latest;

  @override
  Future<Map<String, DateTime>> read() async => _latest.value;

  @override
  Future<void> markRead(String snackId, DateTime at) async {
    if (_latest.value.containsKey(snackId)) return;
    final next = {..._latest.value, snackId: at.toUtc()};
    await _db.customStatement(
      'INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?)',
      [
        _key,
        jsonEncode({
          for (final e in next.entries) e.key: e.value.millisecondsSinceEpoch,
        }),
      ],
    );
    _latest.value = Map.unmodifiable(next);
  }

  @override
  Stream<Map<String, DateTime>> watch() => _latest.stream;

  Future<void> close() => _latest.close();
}

/// [WorkoutImportStore] kept as one JSON row of the `settings` table,
/// under [key]: `workout_import` for workouts, `sleep_import` for sleep,
/// `steps_import` for steps.
final class SqlWorkoutImportStore implements WorkoutImportStore {
  SqlWorkoutImportStore._(this._db, this._key, WorkoutImportState initial)
    : _latest = Latest(initial);

  /// Loads what is stored, so [watch] can emit it at once.
  static Future<SqlWorkoutImportStore> open(
    SteadyDatabase db, {
    String key = workoutKey,
  }) async {
    final row = await db
        .customSelect(
          'SELECT value FROM settings WHERE key = ?',
          variables: [Variable(key)],
        )
        .getSingleOrNull();
    final json = row == null ? null : jsonDecode(row.read<String>('value'));
    return SqlWorkoutImportStore._(
      db,
      key,
      json is Map<String, Object?> ? decode(json) : WorkoutImportState(),
    );
  }

  static const workoutKey = 'workout_import';
  static const sleepKey = 'sleep_import';
  static const stepsKey = 'steps_import';
  static const glucoseExportKey = 'glucose_export';

  final String _key;

  final SteadyDatabase _db;
  final Latest<WorkoutImportState> _latest;

  @override
  Future<WorkoutImportState> read() async => _latest.value;

  @override
  Future<void> write(WorkoutImportState state) async {
    await _db.customStatement(
      'INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?)',
      [_key, jsonEncode(encode(state))],
    );
    _latest.value = state;
  }

  @override
  Stream<WorkoutImportState> watch() => _latest.stream;

  Future<void> close() => _latest.close();

  static Map<String, Object?> encode(WorkoutImportState s) => {
    'enabled': s.enabled,
    'lastRun': s.lastRun?.millisecondsSinceEpoch,
    'handled': {
      for (final e in s.handled.entries) e.key: e.value.millisecondsSinceEpoch,
    },
  };

  /// Unknown or broken fields fall back to the defaults.
  static WorkoutImportState decode(Map<String, Object?> json) {
    DateTime? time(Object? ms) =>
        ms is int ? DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true) : null;
    final handled = <String, DateTime>{};
    final raw = json['handled'];
    if (raw is Map<String, Object?>) {
      raw.forEach((id, ms) {
        final t = time(ms);
        if (t != null) handled[id] = t;
      });
    }
    return WorkoutImportState(
      enabled: json['enabled'] == true,
      lastRun: time(json['lastRun']),
      handled: handled,
    );
  }
}

/// A preset's own limits win over stored ones. Settings saved before
/// presets existed hold only low and high: the standard range when they
/// match it, a custom one otherwise. Limits that are out of order or out
/// of bounds fall back to the standard range.
(RangePreset, TargetRange) _decodeRange(Map<String, Object?> json) {
  double number(String key, double fallback) {
    final v = json[key];
    return v is num ? v.toDouble() : fallback;
  }

  const std = TargetRange.standard;
  final stored = TargetRange.tryCreate(
    veryLow: number('targetVeryLow', std.veryLow),
    low: number('targetLow', std.low),
    high: number('targetHigh', std.high),
    veryHigh: number('targetVeryHigh', std.veryHigh),
  );
  final name = json['rangePreset'];
  final preset = name is String
      ? RangePreset.values.asNameMap()[name]
      : (stored == null || stored == std
            ? RangePreset.standard
            : RangePreset.custom);
  if (preset == null || stored == null && preset == RangePreset.custom) {
    return (RangePreset.standard, std);
  }
  return (preset, preset.range ?? stored!);
}
