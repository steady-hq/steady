import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import '../models/ui_models.dart';
import 'monotone.dart';

/// Where things go: time to x, glucose to y, inside the plot area.
class ChartGeometry {
  ChartGeometry({
    required this.size,
    required this.window,
    required this.yMax,
    required double gutter,
  }) : plot = Rect.fromLTRB(
         0,
         topInset,
         (size.width - gutter).clamp(1.0, double.infinity),
         (size.height - bottomInset).clamp(topInset + 1, double.infinity),
       ),
       _startMs = window.start.millisecondsSinceEpoch,
       _spanMs =
           (window.end.millisecondsSinceEpoch -
                   window.start.millisecondsSinceEpoch)
               .clamp(1, 1 << 62);

  /// Room above the plot for event labels and below it for time labels.
  static const topInset = 18.0;
  static const bottomInset = 26.0;
  static const yMin = 40.0;

  /// 40 to 220 mg/dL, so the usual target band fills most of the plot,
  /// growing to 260, 300, 400 or 500 when the data needs it. Steps, not a
  /// fit to the data, so the scale holds still while the chart is dragged.
  static double yMaxFor(ChartSeries series) {
    var top = 0.0;
    for (final seg in series.segments) {
      for (final p in seg) {
        final v = p.bucketMax ?? p.mgdl;
        if (v > top) top = v;
        if (p.mgdl > top) top = p.mgdl;
      }
    }
    if (top <= 210) return 220;
    if (top <= 250) return 260;
    if (top <= 300) return 300;
    if (top <= 400) return 400;
    return 500;
  }

  final Size size;
  final TimeWindow window;
  final double yMax;
  final Rect plot;
  final int _startMs;
  final int _spanMs;

  double xOfMs(int ms) => plot.left + (ms - _startMs) / _spanMs * plot.width;

  double xOf(DateTime t) => xOfMs(t.millisecondsSinceEpoch);

  double yOf(double mgdl) {
    final v = mgdl.clamp(yMin, yMax);
    return plot.bottom - (v - yMin) / (yMax - yMin) * plot.height;
  }
}

/// A plotted reading with its position.
class ScenePoint {
  const ScenePoint(this.point, this.x, this.y);
  final ChartPoint point;
  final double x;
  final double y;
}

/// Everything about the chart that depends only on the data and the size:
/// positions and paths. Building it is the expensive part of the chart, so
/// it is built once per change of data, window or size, and never while
/// scrubbing.
class ChartScene {
  ChartScene._({
    required this.geometry,
    required this.band,
    required this.line,
    required this.bridges,
    required this.area,
    required this.extents,
    required this.bandEdges,
    required this.points,
    required this.peak,
    required this.latest,
  });

  factory ChartScene.build({
    required ChartSeries series,
    required RangeBand band,
    required TimeWindow window,
    required Size size,
    required double gutter,
    double? yMax,
  }) {
    final geo = ChartGeometry(
      size: size,
      window: window,
      yMax: yMax ?? ChartGeometry.yMaxFor(series),
      gutter: gutter,
    );
    final plot = geo.plot;
    final line = Path();
    final area = Path();
    final extents = Path();
    final points = <ScenePoint>[];
    ScenePoint? peak;

    for (final seg in series.segments) {
      // Positions; a point that does not move forward in x is skipped so
      // the interpolation always has increasing x.
      final xs = <double>[], ys = <double>[];
      for (final p in seg) {
        final x = geo.xOf(p.time);
        if (xs.isNotEmpty && x <= xs.last) continue;
        final y = geo.yOf(p.mgdl);
        xs.add(x);
        ys.add(y);
        final sp = ScenePoint(p, x, y);
        points.add(sp);
        if (x >= plot.left && x <= plot.right) {
          if (peak == null || p.mgdl > peak.point.mgdl) peak = sp;
        }
        final lo = p.bucketMin, hi = p.bucketMax;
        if (lo != null && hi != null && hi - lo > 8) {
          extents
            ..moveTo(x, geo.yOf(hi))
            ..lineTo(x, geo.yOf(lo));
        }
      }
      if (xs.isEmpty) continue;
      if (xs.length == 1) {
        // A lone reading: a round-capped stub draws it as a dot.
        line
          ..moveTo(xs[0] - 0.01, ys[0])
          ..lineTo(xs[0] + 0.01, ys[0]);
        continue;
      }
      final Float64List m = monotoneTangents(xs, ys);
      line.moveTo(xs[0], ys[0]);
      area
        ..moveTo(xs[0], plot.bottom)
        ..lineTo(xs[0], ys[0]);
      for (var i = 0; i < xs.length - 1; i++) {
        final third = (xs[i + 1] - xs[i]) / 3;
        final c1x = xs[i] + third, c1y = ys[i] + m[i] * third;
        final c2x = xs[i + 1] - third, c2y = ys[i + 1] - m[i + 1] * third;
        line.cubicTo(c1x, c1y, c2x, c2y, xs[i + 1], ys[i + 1]);
        area.cubicTo(c1x, c1y, c2x, c2y, xs[i + 1], ys[i + 1]);
      }
      area
        ..lineTo(xs.last, plot.bottom)
        ..close();
    }

    // Bridges: straight dashes, 4 on, 3 off, from one segment's end to
    // the next one's start.
    final bridges = Path();
    for (final (a, b) in series.bridges) {
      final x0 = geo.xOf(a.time), y0 = geo.yOf(a.mgdl);
      final x1 = geo.xOf(b.time), y1 = geo.yOf(b.mgdl);
      final dx = x1 - x0, dy = y1 - y0;
      final length = sqrt(dx * dx + dy * dy);
      if (length < 1) continue;
      for (var d = 0.0; d < length; d += 7) {
        final e = (d + 4).clamp(0.0, length);
        bridges
          ..moveTo(x0 + dx * d / length, y0 + dy * d / length)
          ..lineTo(x0 + dx * e / length, y0 + dy * e / length);
      }
    }

    // Dotted band edges: 2 on, 4 off.
    final bandEdges = Path();
    for (final v in [band.low, band.high]) {
      final y = geo.yOf(v);
      for (var x = plot.left; x < plot.right; x += 6) {
        bandEdges
          ..moveTo(x, y)
          ..lineTo((x + 2).clamp(plot.left, plot.right), y);
      }
    }

    ScenePoint? latest;
    for (final p in points.reversed) {
      if (p.x <= plot.right + 0.5) {
        if (p.x >= plot.left) latest = p;
        break;
      }
    }

    return ChartScene._(
      geometry: geo,
      band: band,
      line: line,
      bridges: bridges,
      area: area,
      extents: extents,
      bandEdges: bandEdges,
      points: points,
      peak: peak,
      latest: latest,
    );
  }

  final ChartGeometry geometry;
  final RangeBand band;

  /// The glucose line of every segment.
  final Path line;

  /// Dashed straight lines across gaps the history has not caught up with.
  final Path bridges;

  /// The line closed down to the bottom of the plot, for spike shading.
  final Path area;

  /// One vertical stroke per downsampled column with a wide spread.
  final Path extents;
  final Path bandEdges;

  /// Every plotted reading, left to right.
  final List<ScenePoint> points;

  /// The highest reading in view.
  final ScenePoint? peak;

  /// The newest reading in view.
  final ScenePoint? latest;

  /// The reading nearest to [x], if one is within [reach] pixels.
  ScenePoint? nearest(double x, {double reach = 12}) {
    if (points.isEmpty) return null;
    var lo = 0, hi = points.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (points[mid].x < x) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    ScenePoint? best;
    var bestDx = reach;
    final plot = geometry.plot;
    for (final i in [lo - 1, lo]) {
      if (i < 0 || i >= points.length) continue;
      final p = points[i];
      if (p.x < plot.left - 0.5 || p.x > plot.right + 0.5) continue;
      final dx = (p.x - x).abs();
      if (dx <= bestDx) {
        bestDx = dx;
        best = p;
      }
    }
    return best;
  }
}

/// The vertical grid times for [window]: every hour up to a 3 h window,
/// every 2 h up to 6 h, every 3 h up to 12 h, every 6 h up to 24 h, then
/// every 12 h and whole days. Aligned to the device's local wall clock,
/// whatever time zone the window's instants are given in, because the
/// labels under them show local time.
List<DateTime> chartTicks(TimeWindow window) {
  final span = window.duration;
  if (span <= Duration.zero) return const [];
  final int stepHours;
  if (span <= const Duration(hours: 3)) {
    stepHours = 1;
  } else if (span <= const Duration(hours: 6)) {
    stepHours = 2;
  } else if (span <= const Duration(hours: 12)) {
    stepHours = 3;
  } else if (span <= const Duration(hours: 25)) {
    stepHours = 6;
  } else if (span <= const Duration(days: 3)) {
    stepHours = 12;
  } else {
    stepHours = 24 * (span.inDays / 7).ceil();
  }
  final s = window.start.toLocal();
  final out = <DateTime>[];
  for (var h = 0; out.length < 64; h += stepHours) {
    // Built from wall-clock fields so ticks stay on whole hours across a
    // daylight-saving change.
    final t = DateTime(s.year, s.month, s.day, h);
    if (t.isAfter(window.end)) break;
    if (!t.isBefore(s)) out.add(t);
  }
  return out;
}
