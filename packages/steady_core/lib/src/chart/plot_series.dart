import 'package:meta/meta.dart';

import '../model/glucose_reading.dart';
import '../model/time_range.dart';

/// One point of a chart line.
///
/// A point is always a real reading: its [time] and [mgdl] are never
/// averaged or moved. When a point stands for a pixel column that held more
/// history readings than were kept, [bucketMin] and [bucketMax] carry the
/// extent of the whole column.
@immutable
final class PlotPoint {
  const PlotPoint({
    required this.time,
    required this.mgdl,
    this.kind = ReadingKind.history,
    this.bucketMin,
    this.bucketMax,
  });

  /// UTC.
  final DateTime time;
  final double mgdl;
  final ReadingKind kind;
  final double? bucketMin;
  final double? bucketMax;

  @override
  bool operator ==(Object other) =>
      other is PlotPoint &&
      other.time == time &&
      other.mgdl == mgdl &&
      other.kind == kind &&
      other.bucketMin == bucketMin &&
      other.bucketMax == bucketMax;

  @override
  int get hashCode => Object.hash(time, mgdl, kind, bucketMin, bucketMax);

  @override
  String toString() =>
      'PlotPoint(${time.toIso8601String()}, $mgdl, ${kind.name})';
}

/// What a chart draws for one window at one width: runs of points with a
/// break wherever data is missing, and the bridges a chart draws dashed
/// across a break the history has not caught up with yet. Built by
/// [buildPlotSeries].
@immutable
final class PlotSeries {
  const PlotSeries({
    required this.window,
    required this.segments,
    this.bridges = const [],
  });

  static final empty = PlotSeries(
    window: TimeRange(DateTime.utc(1970), DateTime.utc(1970)),
    segments: const [],
  );

  /// The window the series was built for. Each segment may hold one point
  /// just outside it on either side, so the line runs to the edge.
  final TimeRange window;

  /// Oldest first; times strictly increase within and across segments.
  final List<List<PlotPoint>> segments;

  /// Pairs of points, each the last of one segment and the first of the
  /// next, to be joined by a dashed line: live readings that run ahead of
  /// a history that arrives late. Oldest first.
  final List<(PlotPoint, PlotPoint)> bridges;

  bool get isEmpty => segments.isEmpty;
  int get pointCount => segments.fold(0, (n, s) => n + s.length);

  Iterable<PlotPoint> get points => segments.expand((s) => s);

  /// The highest point inside [window], or null when there is none.
  PlotPoint? get peak {
    PlotPoint? best;
    for (final p in points) {
      if (!window.contains(p.time)) continue;
      if (best == null || p.mgdl > best.mgdl) best = p;
    }
    return best;
  }

  @override
  String toString() =>
      'PlotSeries(${segments.length} segments, $pointCount points, '
      '${bridges.length} bridges)';
}
