import 'package:flutter/foundation.dart';

/// Small immutable models the components take. The app maps domain state
/// to these; values arrive preformatted (strings with unit labels), so
/// components never convert units or compute metrics.

enum GlucoseUnit { mgdl, mmol }

enum SampleKind { live, history }

enum TrendArrow { risingFast, rising, steady, falling, fallingFast, unknown }

enum GlucoseBand { veryLow, low, inRange, high, veryHigh }

enum EventKind { meal, activity, note, sleep }

enum SourceState { needsSetup, connecting, connected, stale, error }

/// One plotted point. [bucketMin]/[bucketMax] are set when logic has
/// downsampled several readings into one pixel bucket.
@immutable
class ChartPoint {
  const ChartPoint({
    required this.time,
    required this.mgdl,
    this.bucketMin,
    this.bucketMax,
    this.kind = SampleKind.history,
  });

  final DateTime time;
  final double mgdl;
  final double? bucketMin;
  final double? bucketMax;
  final SampleKind kind;

  @override
  bool operator ==(Object other) =>
      other is ChartPoint &&
      other.time == time &&
      other.mgdl == mgdl &&
      other.bucketMin == bucketMin &&
      other.bucketMax == bucketMax &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(time, mgdl, bucketMin, bucketMax, kind);
}

/// Gap-split segments of points, already downsampled by logic, and the
/// [bridges] drawn dashed across a gap: the last point of one segment and
/// the first of the next, where the newest readings run ahead of a history
/// that arrives late.
@immutable
class ChartSeries {
  const ChartSeries(this.segments, {this.bridges = const []});

  static const empty = ChartSeries([]);

  final List<List<ChartPoint>> segments;
  final List<(ChartPoint, ChartPoint)> bridges;

  bool get isEmpty => segments.every((s) => s.isEmpty) && bridges.isEmpty;

  @override
  bool operator ==(Object other) =>
      other is ChartSeries &&
      listEquals(
        segments.map((s) => Object.hashAll(s)).toList(),
        other.segments.map((s) => Object.hashAll(s)).toList(),
      ) &&
      listEquals(bridges, other.bridges);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(segments.map(Object.hashAll)),
    Object.hashAll(bridges),
  );
}

/// Target range in mg/dL. Labels for it arrive formatted.
@immutable
class RangeBand {
  const RangeBand({this.low = 70, this.high = 180});

  final double low;
  final double high;

  @override
  bool operator ==(Object other) =>
      other is RangeBand && other.low == low && other.high == high;

  @override
  int get hashCode => Object.hash(low, high);
}

@immutable
class ChartEvent {
  const ChartEvent({
    required this.id,
    required this.time,
    required this.kind,
    required this.label,
    this.end,
  });

  final String id;
  final DateTime time;
  final DateTime? end;
  final EventKind kind;
  final String label;

  @override
  bool operator ==(Object other) =>
      other is ChartEvent &&
      other.id == id &&
      other.time == time &&
      other.end == end &&
      other.kind == kind &&
      other.label == label;

  @override
  int get hashCode => Object.hash(id, time, end, kind, label);
}

@immutable
class SpikeSpan {
  const SpikeSpan({
    required this.id,
    required this.start,
    required this.end,
    required this.baseline,
    required this.peak,
  });

  final String id;
  final DateTime start;
  final DateTime end;
  final double baseline;
  final double peak;

  @override
  bool operator ==(Object other) =>
      other is SpikeSpan &&
      other.id == id &&
      other.start == start &&
      other.end == end &&
      other.baseline == baseline &&
      other.peak == peak;

  @override
  int get hashCode => Object.hash(id, start, end, baseline, peak);
}

@immutable
class TimeWindow {
  const TimeWindow(this.start, this.end);

  final DateTime start;
  final DateTime end;

  Duration get duration => end.difference(start);

  @override
  bool operator ==(Object other) =>
      other is TimeWindow && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);
}

/// The current reading, formatted.
@immutable
class GlucoseReadout {
  const GlucoseReadout({
    required this.value,
    required this.unitLabel,
    required this.trend,
    required this.trendLabel,
    required this.band,
  });

  /// e.g. "115" or "6.4".
  final String value;

  /// e.g. "mg/dL".
  final String unitLabel;
  final TrendArrow trend;

  /// e.g. "Steady", "Rising".
  final String trendLabel;
  final GlucoseBand band;

  @override
  bool operator ==(Object other) =>
      other is GlucoseReadout &&
      other.value == value &&
      other.unitLabel == unitLabel &&
      other.trend == trend &&
      other.trendLabel == trendLabel &&
      other.band == band;

  @override
  int get hashCode => Object.hash(value, unitLabel, trend, trendLabel, band);
}

@immutable
class MetricTile {
  const MetricTile({
    required this.value,
    required this.label,
    this.suffix,
    this.note,
  });

  /// e.g. "74".
  final String value;

  /// e.g. "%", shown smaller after the value.
  final String? suffix;

  /// e.g. "In range".
  final String label;

  /// A quiet line under the label, e.g. "was 136".
  final String? note;

  @override
  bool operator ==(Object other) =>
      other is MetricTile &&
      other.value == value &&
      other.suffix == suffix &&
      other.label == label &&
      other.note == note;

  @override
  int get hashCode => Object.hash(value, suffix, label, note);
}

/// Fractions of time in each band; they should sum to 1.
@immutable
class TimeInRangeBreakdown {
  const TimeInRangeBreakdown({
    required this.veryLow,
    required this.low,
    required this.inRange,
    required this.high,
    required this.veryHigh,
  });

  final double veryLow;
  final double low;
  final double inRange;
  final double high;
  final double veryHigh;

  List<(GlucoseBand, double)> get parts => [
    (GlucoseBand.veryLow, veryLow),
    (GlucoseBand.low, low),
    (GlucoseBand.inRange, inRange),
    (GlucoseBand.high, high),
    (GlucoseBand.veryHigh, veryHigh),
  ];

  @override
  bool operator ==(Object other) =>
      other is TimeInRangeBreakdown &&
      other.veryLow == veryLow &&
      other.low == low &&
      other.inRange == inRange &&
      other.high == high &&
      other.veryHigh == veryHigh;

  @override
  int get hashCode => Object.hash(veryLow, low, inRange, high, veryHigh);
}

@immutable
class AgpBucket {
  const AgpBucket({
    required this.minuteOfDay,
    required this.p5,
    required this.p25,
    required this.p50,
    required this.p75,
    required this.p95,
  });

  final int minuteOfDay;
  final double p5;
  final double p25;
  final double p50;
  final double p75;
  final double p95;
}

@immutable
class AgpPercentiles {
  const AgpPercentiles(this.buckets);

  final List<AgpBucket> buckets;
}

@immutable
class SourceStatus {
  const SourceStatus({
    required this.name,
    required this.state,
    required this.detail,
  });

  /// e.g. "Apple Health".
  final String name;
  final SourceState state;

  /// e.g. "2 min ago" or "Last updated 12 min ago".
  final String detail;

  @override
  bool operator ==(Object other) =>
      other is SourceStatus &&
      other.name == name &&
      other.state == state &&
      other.detail == detail;

  @override
  int get hashCode => Object.hash(name, state, detail);
}

/// A meal, activity or note in a day's list.
@immutable
class MomentRow {
  const MomentRow({
    required this.id,
    required this.time,
    required this.kind,
    required this.title,
    required this.subtitle,
    this.delta,
    this.band,
  });

  final String id;

  /// e.g. "07:35".
  final String time;
  final EventKind kind;
  final String title;
  final String subtitle;

  /// e.g. "+72".
  final String? delta;

  /// Band of the peak after this moment, when known.
  final GlucoseBand? band;

  @override
  bool operator ==(Object other) =>
      other is MomentRow &&
      other.id == id &&
      other.time == time &&
      other.kind == kind &&
      other.title == title &&
      other.subtitle == subtitle &&
      other.delta == delta &&
      other.band == band;

  @override
  int get hashCode => Object.hash(id, time, kind, title, subtitle, delta, band);
}
