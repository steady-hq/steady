import 'dart:math' as math;

import 'package:steady_core/steady_core.dart';

import '../copy/shell_copy.dart';
import '../today/today_copy.dart';

/// Builds the [GlanceSnapshot] that the Home Screen and Lock Screen
/// widgets draw. Every word and number is made here, so the native widget
/// code only lays it out.
///
/// The words follow the Home screen: the same value, trend, band and
/// "4 min ago" line, and the same point at which a reading counts as stale.
final class GlanceComposer {
  const GlanceComposer({this.staleAfter = const Duration(minutes: 15)});

  /// Matches [TodayCubit.staleAfter].
  final Duration staleAfter;

  static const shortSpan = Duration(hours: 3);
  static const longSpan = Duration(hours: 12);

  /// Room above and below the curve and the target range, in mg/dL.
  static const chartPadding = 10.0;

  /// Placeholder value while there is no reading.
  static const noValue = '--';
  static const noReadingText = 'No readings yet';

  /// The least change over the last three hours that the watch calls a
  /// rise or a fall, as for a rise on Home.
  static const notableChangeMgdl = MetricThresholds.riseMinMgdl;

  /// Reads the last [longSpan], and all of today, from [readings] and
  /// composes.
  Future<GlanceSnapshot> load(
    GlucoseRepository readings,
    AppSettings settings,
    DateTime now,
  ) async {
    final from = now.subtract(longSpan);
    final midnight = startOfDay(now.toLocal());
    final series = await readings.range(
      midnight.isBefore(from) ? midnight : from,
      now.add(const Duration(minutes: 1)),
    );
    return compose(series, settings, now);
  }

  /// [series] holds at least the last [longSpan] before [now], and today
  /// from local midnight.
  GlanceSnapshot compose(
    GlucoseSeries series,
    AppSettings settings,
    DateTime now,
  ) {
    final unit = settings.unit;
    final range = settings.targetRange;
    final latest = series.latest;
    if (latest == null) {
      return GlanceSnapshot(
        generatedAt: now,
        valueText: noValue,
        unitLabel: unit.label,
        trendLabel: TodayCopy.trend(null),
        isStale: true,
        targetLow: range.low,
        targetHigh: range.high,
        chartLow: range.low - chartPadding * 4,
        chartHigh: range.high + chartPadding * 4,
        moments: [GlanceMoment(now, noReadingText, isStale: true)],
        targetLowText: unit.format(range.low),
        targetHighText: unit.format(range.high),
      );
    }

    final stale = now.difference(latest.time) > staleAfter;
    final trend = stale ? null : series.currentTrend();
    final band = range.classify(latest.mgdl);
    final recent = GlanceComposer.recent(series, unit, now);
    final short = _curve(series, now.subtract(shortSpan), now, 5);
    final long = _curve(series, now.subtract(longSpan), now, 15);
    var lo = math.min(range.low, latest.mgdl);
    var hi = math.max(range.high, latest.mgdl);
    for (final p in long) {
      lo = math.min(lo, p.mgdl);
      hi = math.max(hi, p.mgdl);
    }
    return GlanceSnapshot(
      generatedAt: now,
      readingTime: latest.time,
      mgdl: latest.mgdl,
      valueText: unit.format(latest.mgdl),
      unitLabel: unit.label,
      trend: trend,
      trendLabel: TodayCopy.trend(trend),
      band: band,
      bandLabel: stale ? '' : TodayCopy.band(band),
      isStale: stale,
      targetLow: range.low,
      targetHigh: range.high,
      last3Hours: short,
      last12Hours: long,
      chartLow: math.max(0, lo - chartPadding),
      chartHigh: hi + chartPadding,
      moments: moments(latest.time, now),
      rangeText: GlanceCopy.rangeLine(band, range, unit),
      targetLowText: unit.format(range.low),
      targetHighText: unit.format(range.high),
      recentText: recent?.text ?? '',
      recentTrendText: recent == null || stale
          ? ''
          : GlanceCopy.recentTrend(recent.change, trend),
      today: today(series, range, unit, now, latest.time),
    );
  }

  /// Today, from local midnight before [now] up to [until], the latest
  /// reading, so the figures change only with a new reading. Null before
  /// today's first reading.
  static GlanceToday? today(
    GlucoseSeries series,
    TargetRange range,
    GlucoseUnit unit,
    DateTime now,
    DateTime until,
  ) {
    final midnight = startOfDay(now.toLocal());
    if (!until.isAfter(midnight)) return null;
    final stats = GlucoseStats.of(
      series,
      TimeRange(midnight, until),
      range: range,
    );
    if (!stats.hasData) return null;
    final tir = stats.timeInRanges;
    final above =
        stats.timeInBands[GlucoseBand.high]! +
        stats.timeInBands[GlucoseBand.veryHigh]!;
    return GlanceToday(
      below: tir.veryLow + tir.low,
      inRange: tir.inRange,
      above: tir.aboveRange,
      inRangeText: '${(tir.inRange * 100).round()}%',
      averageText: unit.format(stats.meanMgdl!),
      aboveText: TodayCopy.duration(above),
      belowText: TodayCopy.duration(stats.timeBelowRange),
      coveredText: GlanceCopy.covered(stats.covered),
    );
  }

  /// The biggest rise or fall in the last [shortSpan] before [now], told
  /// in one sentence, or how narrow the readings stayed. Null with fewer
  /// than two readings.
  static RecentSummary? recent(
    GlucoseSeries series,
    GlucoseUnit unit,
    DateTime now,
  ) {
    final rs = series
        .window(
          now.subtract(shortSpan),
          now.add(const Duration(milliseconds: 1)),
        )
        .readings;
    if (rs.length < 2) return null;
    // Biggest rise: a value minus the lowest one before it; biggest fall:
    // the highest one before it minus the value.
    var low = rs.first, high = rs.first;
    var rise = 0.0, fall = 0.0;
    GlucoseReading? riseFrom, fallFrom;
    var lo = rs.first.mgdl, hi = rs.first.mgdl;
    for (final r in rs.skip(1)) {
      if (r.mgdl - low.mgdl > rise) {
        rise = r.mgdl - low.mgdl;
        riseFrom = low;
      }
      if (high.mgdl - r.mgdl > fall) {
        fall = high.mgdl - r.mgdl;
        fallFrom = high;
      }
      if (r.mgdl <= low.mgdl) low = r;
      if (r.mgdl >= high.mgdl) high = r;
      lo = math.min(lo, r.mgdl);
      hi = math.max(hi, r.mgdl);
    }
    if (rise >= notableChangeMgdl && rise >= fall) {
      return RecentSummary(
        RecentChange.rose,
        GlanceCopy.rose(rise, riseFrom!.time, unit),
      );
    }
    if (fall >= notableChangeMgdl) {
      return RecentSummary(
        RecentChange.fell,
        GlanceCopy.fell(fall, fallFrom!.time, unit),
      );
    }
    return RecentSummary(RecentChange.none, GlanceCopy.stayed(lo, hi, unit));
  }

  /// The age line from [now] on: one moment each time its words or the
  /// stale flag change. After an hour the words stop changing ("No reading
  /// since 14:05"), so the list is short.
  List<GlanceMoment> moments(DateTime readingTime, DateTime now) {
    final times = <DateTime>[
      now,
      for (var k = 1; k <= 60; k++) readingTime.add(Duration(minutes: k)),
      readingTime.add(staleAfter + const Duration(seconds: 1)),
    ]..sort();
    final out = <GlanceMoment>[];
    for (final t in times) {
      if (t.isBefore(now)) continue;
      final stale = t.difference(readingTime) > staleAfter;
      final text = TodayCopy.readingAge(readingTime, t, stale);
      if (out.isNotEmpty &&
          out.last.ageText == text &&
          out.last.isStale == stale) {
        continue;
      }
      out.add(GlanceMoment(t, text, isStale: stale));
    }
    return out;
  }

  /// The readings from [from] to [to], keeping the lowest and highest of
  /// every [minutes] bucket so short peaks still show at widget size.
  static List<GlancePoint> _curve(
    GlucoseSeries series,
    DateTime from,
    DateTime to,
    int minutes,
  ) => [
    for (final r
        in series
            .window(from, to.add(const Duration(milliseconds: 1)))
            .resample(Duration(minutes: minutes))
            .readings)
      GlancePoint(r.time, r.mgdl),
  ];
}

/// What the last three hours did, as the watch tells it.
enum RecentChange { rose, fell, none }

/// The sentence for the last three hours, and what it said happened, so
/// the words for now can follow it.
final class RecentSummary {
  const RecentSummary(this.change, this.text);

  final RecentChange change;
  final String text;
}

/// Words for the watch that Home doesn't already have. They describe the
/// readings and never suggest what to do.
abstract final class GlanceCopy {
  /// "In your range of 70–180", "Above your range of 3.9–10.0".
  static String rangeLine(
    GlucoseBand band,
    TargetRange range,
    GlucoseUnit unit,
  ) {
    final where = switch (band) {
      GlucoseBand.veryLow || GlucoseBand.low => 'Below',
      GlucoseBand.inRange => 'In',
      GlucoseBand.high || GlucoseBand.veryHigh => 'Above',
    };
    return '$where your range of '
        '${unit.format(range.low)}–${unit.format(range.high)}';
  }

  /// "Rose 38 after 08:30".
  static String rose(double mgdl, DateTime from, GlucoseUnit unit) =>
      'Rose ${unit.format(mgdl)} after ${formatClock(from)}';

  /// "Fell 42 after 09:10".
  static String fell(double mgdl, DateTime from, GlucoseUnit unit) =>
      'Fell ${unit.format(mgdl)} after ${formatClock(from)}';

  /// "Stayed between 98 and 130", or "Stayed at 112".
  static String stayed(double lo, double hi, GlucoseUnit unit) {
    final a = unit.format(lo), b = unit.format(hi);
    return a == b ? 'Stayed at $a' : 'Stayed between $a and $b';
  }

  /// What follows the sentence while the reading is fresh: "still
  /// rising", "now levelling out", or nothing.
  static String recentTrend(RecentChange change, Trend? trend) {
    final up = trend == Trend.rising || trend == Trend.risingFast;
    final down = trend == Trend.falling || trend == Trend.fallingFast;
    return switch (change) {
      RecentChange.none => '',
      RecentChange.rose when up => 'still rising',
      RecentChange.fell when down => 'still falling',
      _ when up => 'now rising',
      _ when down => 'now falling',
      _ when trend == Trend.flat => 'now levelling out',
      _ => '',
    };
  }

  /// How much of today has readings: "10 h", "40 min".
  static String covered(Duration d) => d.inMinutes < 60
      ? '${d.inMinutes} min'
      : '${(d.inMinutes / 60).round()} h';
}
