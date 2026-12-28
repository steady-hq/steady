import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:steady_core/steady_core.dart';

import 'database.dart';

/// [GlucoseRepository] over the `readings` table.
///
/// [range] reads raw rows with a small margin on each side, resolves them
/// with [GlucoseSeries.resolve] and cuts the window, so the result is the
/// same as resolving everything that is stored. Coarser resolutions are
/// served from the resolution pyramid: per UTC day and level, the resolved
/// and resampled points are cached in `reading_levels` and dropped
/// whenever an upsert changes a reading near that day. A 90-day view reads
/// at most 90 cached rows instead of 130,000 readings.
final class SqlGlucoseRepository implements GlucoseRepository {
  SqlGlucoseRepository(this._db, {this.priority = SourceId.defaultPriority});

  final SteadyDatabase _db;
  final List<SourceId> priority;
  final _changes = StreamController<TimeRange>.broadcast();

  /// How far a reading can influence how its neighbours resolve: the
  /// five-minute source bucket and the 90-second history rule both fit.
  static const _margin = Duration(minutes: 5);
  static const _day = Duration(days: 1);

  @override
  Stream<TimeRange> get changes => _changes.stream;

  @override
  Future<void> upsert(List<GlucoseReading> readings) async {
    if (readings.isEmpty) return;
    // The last reading given for a key wins, as in GlucoseSeries.resolve.
    final incoming = <(String, String, int), GlucoseReading>{};
    var minUs = encodeTime(readings.first.time), maxUs = minUs;
    for (final r in readings) {
      final us = encodeTime(r.time);
      incoming[(r.source.value, r.kind.name, us)] = r;
      if (us < minUs) minUs = us;
      if (us > maxUs) maxUs = us;
    }

    final changed = await _db.transaction(() async {
      final existing = <(String, String, int), (double, String?)>{};
      final rows = await _db
          .customSelect(
            'SELECT source, kind, time, mgdl, trend FROM readings '
            'WHERE time >= ? AND time <= ?',
            variables: [Variable(minUs), Variable(maxUs)],
          )
          .get();
      for (final row in rows) {
        existing[(
          row.read<String>('source'),
          row.read<String>('kind'),
          row.read<int>('time'),
        )] = (
          row.read<double>('mgdl'),
          row.readNullable<String>('trend'),
        );
      }

      final toWrite = <GlucoseReading>[];
      for (final MapEntry(:key, :value) in incoming.entries) {
        final old = existing[key];
        if (old != null &&
            old.$1 == value.mgdl &&
            old.$2 == value.trend?.name) {
          continue;
        }
        toWrite.add(value);
      }
      if (toWrite.isEmpty) return const <DateTime>[];

      await _db.batch((b) {
        for (final r in toWrite) {
          b.customStatement(
            'INSERT OR REPLACE INTO readings (source, kind, time, mgdl, trend) '
            'VALUES (?, ?, ?, ?, ?)',
            [
              r.source.value,
              r.kind.name,
              encodeTime(r.time),
              r.mgdl,
              r.trend?.name,
            ],
          );
        }
      });
      final times = [for (final r in toWrite) r.time];
      final span = TimeRange.covering(times);
      await _db.customStatement(
        'DELETE FROM reading_levels WHERE day >= ? AND day <= ?',
        [
          _dayIndex(span.start.subtract(_margin)),
          _dayIndex(span.end.add(_margin)),
        ],
      );
      return times;
    });

    if (changed.isNotEmpty) _changes.add(TimeRange.covering(changed));
  }

  @override
  Future<List<GlucoseReading>> raw(
    DateTime from,
    DateTime to, {
    SourceId? source,
  }) async {
    final rows = await _db
        .customSelect(
          'SELECT source, kind, time, mgdl, trend FROM readings '
          'WHERE time >= ? AND time < ?${source == null ? '' : ' AND source = ?'} '
          'ORDER BY time, source, kind',
          variables: [
            Variable(encodeTime(from.toUtc())),
            Variable(encodeTime(to.toUtc())),
            if (source != null) Variable(source.value),
          ],
        )
        .get();
    return [for (final row in rows) _decodeRow(row)];
  }

  /// Raw readings in the window widened by the resolution margin, resolved,
  /// then cut back to the window.
  Future<GlucoseSeries> _resolved(DateTime from, DateTime to) async {
    final rows = await raw(from.subtract(_margin), to.add(_margin));
    return GlucoseSeries.resolve(rows, priority: priority).window(from, to);
  }

  @override
  Future<GlucoseSeries> range(
    DateTime from,
    DateTime to, {
    Resolution resolution = Resolution.full,
  }) async {
    from = from.toUtc();
    to = to.toUtc();
    if (!to.isAfter(from)) return GlucoseSeries.empty;
    final bucket = resolution.bucket;
    if (bucket == null) return _resolved(from, to);

    final firstDay = _dayIndex(from);
    final lastDay = _dayIndex(to.subtract(const Duration(microseconds: 1)));
    final fullDays = <int>[
      for (var d = firstDay; d <= lastDay; d++)
        if (!_dayStart(d).isBefore(from) && !_dayStart(d + 1).isAfter(to)) d,
    ];

    final cached = <int, List<GlucoseReading>>{};
    if (fullDays.isNotEmpty) {
      final rows = await _db
          .customSelect(
            'SELECT day, points FROM reading_levels '
            'WHERE level = ? AND day >= ? AND day <= ?',
            variables: [
              Variable(resolution.name),
              Variable(fullDays.first),
              Variable(fullDays.last),
            ],
          )
          .get();
      for (final row in rows) {
        cached[row.read<int>('day')] = _decodePoints(
          row.read<String>('points'),
        );
      }
    }

    // Everything not in the cache is computed from one read of raw rows:
    // the partial days at the edges and any full day not cached yet.
    final missing = [
      for (final d in fullDays)
        if (!cached.containsKey(d)) d,
    ];
    final needsFirst = !fullDays.contains(firstDay);
    final needsLast = !fullDays.contains(lastDay);
    if (missing.isNotEmpty || needsFirst || needsLast) {
      final firstEnd = _dayStart(firstDay + 1).isBefore(to)
          ? _dayStart(firstDay + 1)
          : to;
      final spanStart = needsFirst
          ? from
          : _dayStart(missing.isNotEmpty ? missing.first : lastDay);
      final spanEnd = needsLast
          ? to
          : (missing.isNotEmpty ? _dayStart(missing.last + 1) : firstEnd);
      final resolved = await _resolved(spanStart, spanEnd);
      final fresh = <int, List<GlucoseReading>>{};
      for (final d in missing) {
        fresh[d] = resolved
            .window(_dayStart(d), _dayStart(d + 1))
            .resample(bucket)
            .readings;
      }
      if (fresh.isNotEmpty) {
        await _db.batch((b) {
          for (final MapEntry(:key, :value) in fresh.entries) {
            b.customStatement(
              'INSERT OR REPLACE INTO reading_levels (level, day, points) '
              'VALUES (?, ?, ?)',
              [resolution.name, key, _encodePoints(value)],
            );
          }
        });
        cached.addAll(fresh);
      }
      if (needsFirst) {
        cached[firstDay] = resolved
            .window(from, firstEnd)
            .resample(bucket)
            .readings;
      }
      if (needsLast && lastDay != firstDay) {
        cached[lastDay] = resolved
            .window(_dayStart(lastDay), to)
            .resample(bucket)
            .readings;
      }
    }

    return GlucoseSeries([
      for (var d = firstDay; d <= lastDay; d++) ...?cached[d],
    ]);
  }

  @override
  Future<GlucoseReading?> latest() async {
    final row = await _db
        .customSelect('SELECT max(time) AS t FROM readings')
        .getSingle();
    final newest = row.readNullable<int>('t');
    if (newest == null) return null;
    // The newest resolved reading is in the last five-minute bucket, so a
    // window of three margins resolves it exactly.
    final end = decodeTime(newest + 1000); // series windows are in ms
    final series = await _resolved(end.subtract(_margin * 3), end);
    return series.latest;
  }

  @override
  Future<DateTime?> earliestTime() async {
    final row = await _db
        .customSelect('SELECT min(time) AS t FROM readings')
        .getSingle();
    final oldest = row.readNullable<int>('t');
    return oldest == null ? null : decodeTime(oldest);
  }

  @override
  Future<int> deleteBefore(
    DateTime cutoff, {
    Set<SourceId> except = const {},
  }) async {
    final cut = encodeTime(cutoff.toUtc());
    final kept = [for (final s in except) s.value];
    final where = kept.isEmpty
        ? 'time < ?'
        : 'time < ? AND source NOT IN (${List.filled(kept.length, '?').join(', ')})';
    final gone = await _db.transaction(() async {
      final row = await _db
          .customSelect(
            'SELECT count(*) AS n, min(time) AS t FROM readings WHERE $where',
            variables: [Variable(cut), for (final s in kept) Variable(s)],
          )
          .getSingle();
      final n = row.read<int>('n');
      if (n == 0) return null;
      await _db.customStatement('DELETE FROM readings WHERE $where', [
        cut,
        ...kept,
      ]);
      // Every cached day before the cut, and the day the cut falls in
      // (and its neighbour within the margin), no longer matches.
      await _db.customStatement('DELETE FROM reading_levels WHERE day <= ?', [
        _dayIndex(cutoff.toUtc().add(_margin)),
      ]);
      return (n, decodeTime(row.read<int>('t')));
    });
    if (gone == null) return 0;
    _changes.add(TimeRange(gone.$2, cutoff.toUtc()));
    return gone.$1;
  }

  @override
  Future<int> deleteSource(SourceId source) async {
    final gone = await _db.transaction(() async {
      final row = await _db
          .customSelect(
            'SELECT count(*) AS n, min(time) AS a, max(time) AS b '
            'FROM readings WHERE source = ?',
            variables: [Variable(source.value)],
          )
          .getSingle();
      final n = row.read<int>('n');
      if (n == 0) return null;
      final span = TimeRange.covering([
        decodeTime(row.read<int>('a')),
        decodeTime(row.read<int>('b')),
      ]);
      await _db.customStatement('DELETE FROM readings WHERE source = ?', [
        source.value,
      ]);
      await _db.customStatement(
        'DELETE FROM reading_levels WHERE day >= ? AND day <= ?',
        [
          _dayIndex(span.start.subtract(_margin)),
          _dayIndex(span.end.add(_margin)),
        ],
      );
      return (n, span);
    });
    if (gone == null) return 0;
    _changes.add(gone.$2);
    return gone.$1;
  }

  /// Closes the change stream. The database is closed by its owner.
  Future<void> close() => _changes.close();

  static int _dayIndex(DateTime t) =>
      (t.microsecondsSinceEpoch / _day.inMicroseconds).floor();

  static DateTime _dayStart(int day) => DateTime.fromMicrosecondsSinceEpoch(
    day * _day.inMicroseconds,
    isUtc: true,
  );

  static GlucoseReading _decodeRow(QueryRow row) {
    final trend = row.readNullable<String>('trend');
    return GlucoseReading(
      time: decodeTime(row.read<int>('time')),
      mgdl: row.read<double>('mgdl'),
      source: SourceId(row.read<String>('source')),
      kind: ReadingKind.values.byName(row.read<String>('kind')),
      trend: trend == null ? null : Trend.values.byName(trend),
    );
  }

  static String _encodePoints(List<GlucoseReading> points) => jsonEncode([
    for (final p in points)
      [
        p.time.microsecondsSinceEpoch,
        p.mgdl,
        p.source.value,
        p.kind.name,
        p.trend?.name,
      ],
  ]);

  static List<GlucoseReading> _decodePoints(String json) => [
    for (final p in (jsonDecode(json) as List<Object?>).cast<List<Object?>>())
      GlucoseReading(
        time: decodeTime((p[0] as num).toInt()),
        mgdl: (p[1] as num).toDouble(),
        source: SourceId(p[2] as String),
        kind: ReadingKind.values.byName(p[3] as String),
        trend: p[4] == null ? null : Trend.values.byName(p[4] as String),
      ),
  ];
}
