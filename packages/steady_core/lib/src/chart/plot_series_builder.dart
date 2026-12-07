import '../model/glucose_reading.dart';
import '../model/time_range.dart';
import '../series/glucose_series.dart';
import 'plot_series.dart';

/// Turns [series] into what a chart of [pixelWidth] logical pixels draws
/// for [window].
///
/// 1. The readings inside the window are taken, plus the nearest reading on
///    each side so the line runs to the edge instead of stopping short.
/// 2. The line breaks wherever two readings are more than [maxGap] apart,
///    except where live readings run ahead of the newest history one: they
///    join the line across up to [catchUpGap]. Cloud sources publish their
///    history late (LibreLinkUp's newest graph point often trails the
///    current value by 15 minutes or more), so without this the current
///    value would float apart from the curve until the history catches up.
/// 3. Each pixel column keeps at most two history readings: its lowest and
///    its highest, in time order. A column with one or two readings is kept
///    as it is, so nothing changes until readings are denser than pixels.
///    Kept points are real readings; none is averaged or moved, so a peak
///    is drawn at its true value at every zoom.
/// 4. With [keepLive] (the default) every live reading is kept, whatever
///    the density. For multi-day windows pass readings from a coarse
///    storage level, or set [keepLive] to false to reduce live readings
///    like history ones.
///
/// One pass over the window, so it is cheap enough to run on every
/// viewport change: 90 days of one-minute readings take a few
/// milliseconds.
PlotSeries buildPlotSeries(
  GlucoseSeries series, {
  required TimeRange window,
  required double pixelWidth,
  Duration maxGap = GlucoseSeries.defaultMaxGap,
  Duration catchUpGap = GlucoseSeries.defaultCatchUpGap,
  bool keepLive = true,
}) {
  if (series.isEmpty || window.isEmpty || !(pixelWidth > 0)) {
    return PlotSeries(window: window, segments: const []);
  }
  final readings = series.readings;
  final gapMs = maxGap.inMilliseconds;
  // Live readings after the newest history one: the history has not
  // caught up with them yet.
  var aheadFrom = readings.length;
  while (aheadFrom > 0 && readings[aheadFrom - 1].kind == ReadingKind.live) {
    aheadFrom--;
  }
  final catchUpMs = catchUpGap.inMilliseconds;
  // Whether readings[i] continues the run of readings[i - 1].
  bool joins(int i) {
    final ms = readings[i].time.difference(readings[i - 1].time).inMilliseconds;
    if (ms <= gapMs) return true;
    return i >= aheadFrom && ms <= catchUpMs;
  }

  final startMs = window.start.millisecondsSinceEpoch;
  final spanMs = window.end.millisecondsSinceEpoch - startMs;

  var from = series.lowerBound(window.start);
  var to = series.lowerBound(window.end);
  if (from == to) {
    // Nothing inside. Still draw the line crossing the window when the
    // readings on both sides belong to one run.
    if (from == 0 || to == readings.length) {
      return PlotSeries(window: window, segments: const []);
    }
    final before = readings[from - 1], after = readings[to];
    if (!joins(to)) {
      return PlotSeries(window: window, segments: const []);
    }
    return PlotSeries(
      window: window,
      segments: [
        [_point(before), _point(after)],
      ],
    );
  }
  // One neighbour on each side, if it continues the same run.
  if (from > 0 && joins(from)) from--;
  if (to < readings.length && joins(to)) to++;

  final segments = <List<PlotPoint>>[];
  var current = <PlotPoint>[];

  // State of the pixel column being filled.
  var column = -1 << 62;
  var count = 0; // history readings seen in the column
  GlucoseReading? first, second, lo, hi;
  final live = <GlucoseReading>[];

  void flush() {
    if (count == 0 && live.isEmpty) return;
    if (count <= 2) {
      _emit(current, [?first, ?second, ...live], null, null);
    } else {
      final minV = lo!.mgdl, maxV = hi!.mgdl;
      _emit(
        current,
        identical(lo, hi) ? [lo!, ...live] : [lo!, hi!, ...live],
        minV,
        maxV,
      );
    }
    count = 0;
    first = second = lo = hi = null;
    live.clear();
  }

  for (var i = from; i < to; i++) {
    final r = readings[i];
    final t = r.time.millisecondsSinceEpoch;
    if (i > from && !joins(i)) {
      flush();
      segments.add(current);
      current = <PlotPoint>[];
      column = -1 << 62;
    }
    final c = ((t - startMs) * pixelWidth / spanMs).floor();
    if (c != column) {
      flush();
      column = c;
    }
    if (keepLive && r.kind == ReadingKind.live) {
      live.add(r);
      continue;
    }
    count++;
    if (count == 1) {
      first = lo = hi = r;
    } else {
      if (count == 2) second = r;
      if (r.mgdl < lo!.mgdl) lo = r;
      if (r.mgdl > hi!.mgdl) hi = r;
    }
  }
  flush();
  if (current.isNotEmpty) segments.add(current);
  return PlotSeries(window: window, segments: segments);
}

PlotPoint _point(GlucoseReading r, [double? min, double? max]) => PlotPoint(
  time: r.time,
  mgdl: r.mgdl,
  kind: r.kind,
  bucketMin: min,
  bucketMax: max,
);

/// Appends [kept] to [out] in time order. At most a handful per column, so
/// an insertion sort is the cheapest way to interleave live and history.
void _emit(
  List<PlotPoint> out,
  List<GlucoseReading> kept,
  double? min,
  double? max,
) {
  for (var i = 1; i < kept.length; i++) {
    final r = kept[i];
    var j = i - 1;
    while (j >= 0 && kept[j].time.isAfter(r.time)) {
      kept[j + 1] = kept[j];
      j--;
    }
    kept[j + 1] = r;
  }
  for (final r in kept) {
    // A series may hold a history and a live reading at the same instant;
    // a line needs strictly increasing times, so the later one is skipped.
    if (out.isNotEmpty && !r.time.isAfter(out.last.time)) continue;
    out.add(_point(r, min, max));
  }
}
