import '../model/glucose_reading.dart';
import '../model/source_id.dart';
import '../model/time_range.dart';
import '../model/trend.dart';

/// An immutable, time-sorted run of readings with fast range lookup.
///
/// Times are cached as epoch milliseconds so windowing is a binary search,
/// which keeps chart scrubbing and panning cheap on long histories.
///
/// Raw readings from storage or from several fetches go through
/// [GlucoseSeries.resolve], which applies the two merge rules of the app:
/// source priority per five-minute bucket, and history over live within
/// 90 seconds.
final class GlucoseSeries {
  GlucoseSeries._(this.readings, this._times);

  /// Sorts [readings] by time. No readings are dropped; use
  /// [GlucoseSeries.resolve] for raw data that may hold overlaps.
  factory GlucoseSeries(Iterable<GlucoseReading> readings) {
    final sorted = readings.toList()..sort(_byTimeThenKind);
    return GlucoseSeries._fromSorted(sorted);
  }

  factory GlucoseSeries._fromSorted(List<GlucoseReading> sorted) {
    if (sorted.isEmpty) return empty;
    final times = List<int>.generate(
      sorted.length,
      (i) => sorted[i].time.millisecondsSinceEpoch,
      growable: false,
    );
    return GlucoseSeries._(List.unmodifiable(sorted), times);
  }

  /// Builds the series the app shows from raw readings.
  ///
  /// 1. Readings with the same source, kind and time collapse to the last
  ///    one given.
  /// 2. Where several sources have readings in the same [sourceBucket]
  ///    (five minutes, aligned to the epoch), only the best source by
  ///    [priority] is kept for that bucket.
  /// 3. A live reading within [historyWins] of a history reading is
  ///    dropped. Live readings further from any history reading stay, so a
  ///    short peak seen live never disappears when history catches up.
  ///
  /// The result has strictly increasing times and resolving it again
  /// changes nothing.
  factory GlucoseSeries.resolve(
    Iterable<GlucoseReading> raw, {
    List<SourceId> priority = SourceId.defaultPriority,
    Duration sourceBucket = defaultSourceBucket,
    Duration historyWins = defaultHistoryWins,
  }) {
    final byKey = <(SourceId, ReadingKind, int), GlucoseReading>{};
    for (final r in raw) {
      byKey[(r.source, r.kind, r.time.millisecondsSinceEpoch)] = r;
    }
    if (byKey.isEmpty) return empty;

    // Rank the sources present: listed ones by position, the rest after
    // them in id order so the outcome never depends on input order.
    final sources = {for (final r in byKey.values) r.source}.toList()
      ..sort((a, b) {
        final ia = priority.indexOf(a), ib = priority.indexOf(b);
        final ra = ia < 0 ? priority.length : ia;
        final rb = ib < 0 ? priority.length : ib;
        return ra != rb ? ra.compareTo(rb) : a.compareTo(b);
      });
    var kept = byKey.values.toList();
    if (sources.length > 1) {
      final rank = {for (var i = 0; i < sources.length; i++) sources[i]: i};
      final bucketMs = sourceBucket.inMilliseconds;
      final best = <int, int>{};
      for (final r in kept) {
        final b = r.time.millisecondsSinceEpoch ~/ bucketMs;
        final rk = rank[r.source]!;
        final current = best[b];
        if (current == null || rk < current) best[b] = rk;
      }
      kept = [
        for (final r in kept)
          if (best[r.time.millisecondsSinceEpoch ~/ bucketMs] == rank[r.source])
            r,
      ];
    }

    kept.sort(_byTimeThenKind);
    final history = [
      for (final r in kept)
        if (r.kind == ReadingKind.history) r.time.millisecondsSinceEpoch,
    ];
    if (history.isEmpty || history.length == kept.length) {
      return GlucoseSeries._fromSorted(kept);
    }
    final window = historyWins.inMilliseconds;
    bool nearHistory(int t) {
      var lo = 0, hi = history.length;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        if (history[mid] < t) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      if (lo < history.length && history[lo] - t <= window) return true;
      return lo > 0 && t - history[lo - 1] <= window;
    }

    return GlucoseSeries._fromSorted([
      for (final r in kept)
        if (r.kind == ReadingKind.history ||
            !nearHistory(r.time.millisecondsSinceEpoch))
          r,
    ]);
  }

  static const defaultSourceBucket = Duration(minutes: 5);
  static const defaultHistoryWins = Duration(seconds: 90);
  static const defaultMaxGap = Duration(minutes: 20);

  /// How far back live readings ahead of the history still get a dashed
  /// bridge to the line: cloud history lags the current value (see
  /// `buildPlotSeries`).
  static const defaultCatchUpGap = Duration(minutes: 30);

  static final empty = GlucoseSeries._(const [], const []);

  static int _byTimeThenKind(GlucoseReading a, GlucoseReading b) {
    final c = a.time.compareTo(b.time);
    return c != 0 ? c : a.kind.index.compareTo(b.kind.index);
  }

  /// The readings, oldest first. Unmodifiable.
  final List<GlucoseReading> readings;
  final List<int> _times;

  int get length => readings.length;
  bool get isEmpty => readings.isEmpty;
  bool get isNotEmpty => readings.isNotEmpty;
  GlucoseReading? get first => readings.isEmpty ? null : readings.first;
  GlucoseReading? get latest => readings.isEmpty ? null : readings.last;

  /// From the first reading to just past the last, or null when empty.
  TimeRange? get span => isEmpty
      ? null
      : TimeRange(
          readings.first.time,
          readings.last.time.add(const Duration(milliseconds: 1)),
        );

  /// Index of the first reading at or after [t].
  int lowerBound(DateTime t) {
    final key = t.millisecondsSinceEpoch;
    var lo = 0, hi = _times.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_times[mid] < key) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  GlucoseSeries _slice(int a, int b) {
    if (a == 0 && b == length) return this;
    if (a >= b) return empty;
    return GlucoseSeries._(readings.sublist(a, b), _times.sublist(a, b));
  }

  /// Readings with `from <= time < to`.
  GlucoseSeries window(DateTime from, DateTime to) =>
      _slice(lowerBound(from), lowerBound(to));

  /// Readings inside [range].
  GlucoseSeries within(TimeRange range) => window(range.start, range.end);

  /// The reading closest to [t], if one is within [tolerance].
  GlucoseReading? nearest(
    DateTime t, {
    Duration tolerance = const Duration(minutes: 10),
  }) {
    if (isEmpty) return null;
    final i = lowerBound(t);
    final key = t.millisecondsSinceEpoch;
    GlucoseReading? best;
    var bestDiff = tolerance.inMilliseconds + 1;
    for (final j in [i - 1, i]) {
      if (j < 0 || j >= length) continue;
      final diff = (_times[j] - key).abs();
      if (diff < bestDiff) {
        bestDiff = diff;
        best = readings[j];
      }
    }
    return best;
  }

  /// This series plus [other], resolved again with the merge rules of
  /// [GlucoseSeries.resolve]. Use it to fold a live batch or a history
  /// backfill into what is already on screen.
  GlucoseSeries merge(
    Iterable<GlucoseReading> other, {
    List<SourceId> priority = SourceId.defaultPriority,
  }) => GlucoseSeries.resolve(readings.followedBy(other), priority: priority);

  /// Splits into contiguous runs, breaking where readings are more than
  /// [maxGap] apart (sensor warm-up, signal loss), so a chart never draws a
  /// line across missing data.
  List<GlucoseSeries> segments({Duration maxGap = defaultMaxGap}) {
    if (isEmpty) return const [];
    final out = <GlucoseSeries>[];
    var start = 0;
    final gap = maxGap.inMilliseconds;
    for (var i = 1; i < length; i++) {
      if (_times[i] - _times[i - 1] > gap) {
        out.add(_slice(start, i));
        start = i;
      }
    }
    out.add(_slice(start, length));
    return out;
  }

  /// The stretches without data longer than [maxGap], between readings.
  List<TimeRange> gaps({Duration maxGap = defaultMaxGap}) {
    final out = <TimeRange>[];
    final gap = maxGap.inMilliseconds;
    for (var i = 1; i < length; i++) {
      if (_times[i] - _times[i - 1] > gap) {
        out.add(TimeRange(readings[i - 1].time, readings[i].time));
      }
    }
    return out;
  }

  /// Keeps the lowest and the highest reading of every [bucket] (aligned to
  /// the epoch), in time order, so peaks and dips survive at coarse levels.
  GlucoseSeries resample(Duration bucket) {
    final width = bucket.inMilliseconds;
    if (width <= 0) throw ArgumentError.value(bucket, 'bucket');
    if (length < 3) return this;
    final out = <GlucoseReading>[];
    var start = 0;
    void flush(int end) {
      var minI = start, maxI = start;
      for (var i = start + 1; i < end; i++) {
        if (readings[i].mgdl < readings[minI].mgdl) minI = i;
        if (readings[i].mgdl > readings[maxI].mgdl) maxI = i;
      }
      if (minI == maxI) {
        out.add(readings[minI]);
      } else if (minI < maxI) {
        out
          ..add(readings[minI])
          ..add(readings[maxI]);
      } else {
        out
          ..add(readings[maxI])
          ..add(readings[minI]);
      }
    }

    for (var i = 1; i < length; i++) {
      if (_times[i] ~/ width != _times[start] ~/ width) {
        flush(i);
        start = i;
      }
    }
    flush(length);
    return out.length == length ? this : GlucoseSeries._fromSorted(out);
  }

  /// Rate of change in mg/dL per minute over the last [span] of the series,
  /// as a least-squares slope so one noisy point does not flip the arrow.
  /// NaN when there are fewer than two readings in the span.
  double rateOfChange({Duration span = const Duration(minutes: 15)}) {
    if (length < 2) return double.nan;
    final end = _times.last;
    final from = end - span.inMilliseconds;
    var n = 0;
    var sx = 0.0, sy = 0.0, sxx = 0.0, sxy = 0.0;
    for (var i = length - 1; i >= 0 && _times[i] >= from; i--) {
      final x = (_times[i] - end) / 60000.0;
      final y = readings[i].mgdl;
      n++;
      sx += x;
      sy += y;
      sxx += x * x;
      sxy += x * y;
    }
    if (n < 2) return double.nan;
    final denom = n * sxx - sx * sx;
    if (denom.abs() < 1e-9) return double.nan;
    return (n * sxy - sx * sy) / denom;
  }

  /// The trend the source reported for the latest reading, else one
  /// computed from the slope, else null.
  Trend? currentTrend() {
    final last = latest;
    if (last == null) return null;
    return last.trend ?? Trend.fromRate(rateOfChange());
  }

  /// Lowest and highest value, or null when empty.
  double? get minMgdl {
    if (isEmpty) return null;
    var m = readings.first.mgdl;
    for (final r in readings) {
      if (r.mgdl < m) m = r.mgdl;
    }
    return m;
  }

  double? get maxMgdl {
    if (isEmpty) return null;
    var m = readings.first.mgdl;
    for (final r in readings) {
      if (r.mgdl > m) m = r.mgdl;
    }
    return m;
  }

  @override
  String toString() => 'GlucoseSeries($length readings)';
}
