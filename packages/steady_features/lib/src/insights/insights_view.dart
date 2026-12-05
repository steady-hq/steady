import '../learn/read_triggers.dart';

import 'package:meta/meta.dart';
import 'package:steady_core/steady_core.dart';

import '../copy/formats.dart';
import '../copy/insight_copy.dart';
import '../copy/range_copy.dart';
import '../copy/templates.dart';
import 'insights_page.dart';

/// The numbers on the Insights screen that have a "What is this?" sheet.
enum InsightsMetric { timeInRange, average, gmi, variability, wear }

/// One value in the metric strip, formatted.
@immutable
final class MetricValue {
  const MetricValue(
    this.metric,
    this.value,
    this.label, {
    this.suffix,
    this.previous,
  });

  final InsightsMetric metric;

  /// e.g. "146", or "–" without data.
  final String value;
  final String? suffix;
  final String label;

  /// The same number for the period before, e.g. "was 136"; null when
  /// that period has no data.
  final String? previous;

  @override
  bool operator ==(Object other) =>
      other is MetricValue &&
      other.metric == metric &&
      other.value == value &&
      other.suffix == suffix &&
      other.label == label &&
      other.previous == previous;

  @override
  int get hashCode => Object.hash(metric, value, suffix, label, previous);

  @override
  String toString() =>
      '$label: $value${suffix ?? ''}${previous == null ? '' : ' ($previous)'}';
}

/// Which way time in range moved against the period before.
enum RangeChange { up, down, same }

/// One week in the week-by-week row of the long view.
@immutable
final class WeekBar {
  const WeekBar({
    required this.page,
    required this.value,
    required this.fraction,
    required this.label,
    required this.semantics,
    this.current = false,
  });

  /// The week page a tap opens.
  final InsightsPage page;

  /// Time in range as a whole percent, e.g. "74", or "–" without data.
  final String value;

  /// Time in range 0 to 1 for the bar's height; null without data.
  final double? fraction;

  /// The week's Monday, e.g. "7 Sep", on every third bar and the last;
  /// empty otherwise so the labels do not crowd.
  final String label;

  /// e.g. "Week of 7 Sep: 71% in range".
  final String semantics;

  /// The week that holds today, still running.
  final bool current;

  @override
  bool operator ==(Object other) =>
      other is WeekBar &&
      other.page == page &&
      other.value == value &&
      other.fraction == fraction &&
      other.label == label &&
      other.current == current;

  @override
  int get hashCode => Object.hash(page, value, fraction, label, current);
}

/// Everything the Insights screen shows for one page, already formatted.
/// Built by [InsightsView.compute], a pure function of the data.
@immutable
final class InsightsView {
  const InsightsView({
    required this.page,
    required this.span,
    required this.title,
    required this.dates,
    required this.earlierLabel,
    required this.laterLabel,
    required this.unit,
    required this.range,
    required this.hasData,
    required this.timeInRange,
    required this.timeInRangeValue,
    required this.rangeCaption,
    this.rangeGoal,
    this.comparison,
    this.change,
    required this.timeInRangeSemantics,
    required this.legend,
    required this.metrics,
    required this.earlyEstimate,
    this.weeks = const [],
    required this.agp,
    required this.agpTimeLabels,
    required this.agpBandLabels,
    required this.agpSemantics,
    required this.overnight,
    required this.patterns,
    required this.basis,
    required this.footer,
    this.readTriggers = const [],
  });

  /// Computes [page] as of [now]. [series] must cover the page and the
  /// period before it (and, on the long view, its thirteen weeks).
  factory InsightsView.compute({
    required GlucoseSeries series,
    required InsightsPage page,
    required DateTime now,
    AppSettings settings = const AppSettings(),
    Iterable<MealEntry> meals = const [],
    Iterable<ActivityEntry> activities = const [],
    Iterable<ActivitySample> samples = const [],
    bool use24h = true,
  }) {
    final range = settings.targetRange;
    final f = Formats(unit: settings.unit, use24h: use24h);
    final copy = InsightCopy(f);
    final span = page.spanAt(now);
    final full = page.fullSpanAt(now);
    final stats = GlucoseStats.of(series, span, range: range);
    final before = GlucoseStats.of(series, page.previousAt(now), range: range);
    final tir = stats.timeInRanges;
    final hasData = stats.hasData;
    String pct(double fraction) => hasData ? f.percent(fraction) : '–';
    final lastDay = full.end.subtract(const Duration(days: 1));
    final days = span.duration.inHours / 24;

    final agp = AgpProfile.of(series, span);
    final bins = [for (final b in agp.bins) ?b];

    // Up or down against the period before, in whole points.
    String? comparison;
    RangeChange? change;
    if (hasData && before.hasData) {
      final now100 = (tir.inRange * 100).round();
      final was = (before.timeInRanges.inRange * 100).round();
      final points = (now100 - was).abs();
      change = now100 > was
          ? RangeChange.up
          : now100 < was
          ? RangeChange.down
          : RangeChange.same;
      comparison = fill(
        switch (change) {
          RangeChange.up => Templates.compareUp,
          RangeChange.down => Templates.compareDown,
          RangeChange.same => Templates.compareSame,
        },
        {
          if (change != RangeChange.same)
            'points': f.count(points, 'point', 'points'),
          'previous': _previousName(page),
          'value': '$was%',
        },
      );
    }

    return InsightsView(
      page: page,
      span: span,
      title: _title(page, full, now, f),
      dates: page.isCurrent
          ? fill(Templates.insightsDatesSoFar, {
              'start': f.dayMonth(full.start),
            })
          : fill(Templates.insightsDates, {
              'start': f.dayMonth(full.start),
              'end': f.dayMonth(lastDay),
            }),
      earlierLabel: fill(Templates.insightsEarlier, {
        'period': _unitName(page.period),
      }),
      laterLabel: fill(Templates.insightsLater, {
        'period': _unitName(page.period),
      }),
      unit: settings.unit,
      range: range,
      hasData: hasData,
      timeInRange: tir,
      timeInRangeValue: hasData ? '${(tir.inRange * 100).round()}' : '–',
      rangeCaption: fill(Templates.insightsRange, {
        'low': f.value(range.low),
        'high': f.glucose(range.high),
      }),
      rangeGoal: RangeCopy(f).inRangeGoal(settings.rangePreset),
      comparison: comparison,
      change: change,
      timeInRangeSemantics: fill(Templates.insightsTirSemantics, {
        'share': pct(tir.inRange),
        'low': f.value(range.low),
        'high': f.glucose(range.high),
      }),
      legend: [
        fill(Templates.legendVeryLow, {'share': pct(tir.veryLow)}),
        fill(Templates.legendLow, {'share': pct(tir.low)}),
        fill(Templates.legendHigh, {'share': pct(tir.high)}),
        fill(Templates.legendVeryHigh, {'share': pct(tir.veryHigh)}),
      ],
      metrics: _metrics(stats, before, f),
      // A week is always shorter than the 14 days the line is about, so
      // only longer pages carry it.
      earlyEstimate:
          hasData && page.period != InsightsPeriod.week && stats.isEarlyEstimate
          ? copy.earlyEstimate
          : null,
      weeks: page.period == InsightsPeriod.quarter
          ? _weeks(series, page, now, range, f)
          : const [],
      agp: bins,
      agpTimeLabels: [f.hourMinute(0), f.hourMinute(12), f.hourMinute(24)],
      agpBandLabels: (f.value(range.low), f.value(range.high)),
      agpSemantics: fill(Templates.typicalDaySemantics, {
        'dates': fill(Templates.insightsDates, {
          'start': f.dayMonth(span.start),
          'end': f.dayMonth(lastDay.isAfter(now) ? now : lastDay),
        }),
        'low': f.value(range.low),
        'high': f.glucose(range.high),
      }),
      overnight: _overnight(
        series,
        span,
        span.end,
        range,
        f,
        samples,
        current: page.isCurrent,
      ),
      readTriggers: ReadTrigger.forPeriod(stats),
      patterns: hasData
          ? [
              for (final i in buildInsights(
                series: series,
                now: span.end,
                meals: meals,
                activities: activities,
                samples: samples,
                range: range,
                days: days.ceil(),
              ))
                // The page already compares with the period before.
                if (i is! WeekOverWeekInsight) copy.insight(i),
            ]
          : const [],
      basis: fill(
        hasData ? Templates.insightsBasis : Templates.insightsNoData,
        {'dates': _datesForBasis(page, full, lastDay, f)},
      ),
      footer: copy.footer,
    );
  }

  final InsightsPage page;

  /// What the page covers: up to now on the current page.
  final TimeRange span;

  /// "This week", "Last week", "Week of 9 Nov", "December", "Last 90 days".
  final String title;

  /// "30 Nov to today", "23 Nov to 29 Nov".
  final String dates;

  /// Labels of the arrows, e.g. "Previous week" and "Next week".
  final String earlierLabel;
  final String laterLabel;

  final GlucoseUnit unit;
  final TargetRange range;

  /// False when the page has no sensor readings at all.
  final bool hasData;

  /// Fractions of time in each band, for the range bar.
  final TimeInRanges timeInRange;

  /// e.g. "74", shown large with a "%".
  final String timeInRangeValue;

  /// e.g. "in range 70 to 180 mg/dL".
  final String rangeCaption;

  /// The published time in range goal for the chosen preset, e.g.
  /// "Published goal for this range: over 70%"; null without one.
  final String? rangeGoal;

  /// "Up 4 points from last week (70%)"; null when either period has no
  /// readings.
  final String? comparison;
  final RangeChange? change;

  final String timeInRangeSemantics;

  /// Very low, low, high and very high shares, e.g. "Low 1%".
  final List<String> legend;

  /// Average, GMI, variability and wear, each with the period before.
  final List<MetricValue> metrics;

  /// The early-estimate line, on a month or 90 days with little data;
  /// never on a week.
  final String? earlyEstimate;

  /// The long view's thirteen weeks, oldest first; empty on other pages.
  final List<WeekBar> weeks;

  /// Typical-day buckets with data, in order of time of day.
  final List<AgpBin> agp;
  final List<String> agpTimeLabels;

  /// The band edges in the person's unit, low then high.
  final (String, String) agpBandLabels;
  final String agpSemantics;

  /// What the period shows that a read could be about; see `ReadTrigger`.
  final List<String> readTriggers;

  /// One or two sentences about the nights, or null without night data.
  final String? overnight;

  /// Patterns found in the period, highest priority first.
  final List<InsightText> patterns;

  /// e.g. "Based on sensor data from 23 Nov to 29 Nov."
  final String basis;

  /// The "not medical advice" line.
  final String footer;

  /// Typical-day chart has enough to draw.
  bool get hasAgp => agp.length >= 2;

  /// The "What is this?" text for [metric].
  InsightText info(InsightsMetric metric) => metricInfo(
    metric,
    range: range,
    formats: Formats(unit: unit),
  );

  @override
  bool operator ==(Object other) =>
      other is InsightsView &&
      other.page == page &&
      other.span == span &&
      other.title == title &&
      other.dates == dates &&
      other.unit == unit &&
      other.range == range &&
      other.hasData == hasData &&
      other.timeInRange == timeInRange &&
      other.timeInRangeValue == timeInRangeValue &&
      other.rangeCaption == rangeCaption &&
      other.rangeGoal == rangeGoal &&
      other.comparison == comparison &&
      _listEq(other.legend, legend) &&
      _listEq(other.metrics, metrics) &&
      other.earlyEstimate == earlyEstimate &&
      _listEq(other.weeks, weeks) &&
      _listEq(other.agp, agp) &&
      _listEq(other.agpTimeLabels, agpTimeLabels) &&
      other.agpBandLabels == agpBandLabels &&
      other.overnight == overnight &&
      _listEq(other.patterns, patterns) &&
      other.basis == basis;

  @override
  int get hashCode => Object.hash(
    page,
    span,
    timeInRangeValue,
    comparison,
    Object.hashAll(metrics),
    Object.hashAll(weeks),
    earlyEstimate,
    agp.length,
    overnight,
    Object.hashAll(patterns),
    basis,
  );
}

String _unitName(InsightsPeriod p) => switch (p) {
  InsightsPeriod.week => 'week',
  InsightsPeriod.month => 'month',
  InsightsPeriod.quarter => '90 days',
};

String _title(InsightsPage page, TimeRange full, DateTime now, Formats f) {
  switch (page.period) {
    case InsightsPeriod.week:
      return switch (page.back) {
        0 => Templates.insightsThisWeek,
        1 => Templates.insightsLastWeek,
        _ => fill(Templates.insightsWeekOf, {'date': f.dayMonth(full.start)}),
      };
    case InsightsPeriod.month:
      final m = full.start.toLocal();
      final name = _monthNames[m.month - 1];
      return m.year == now.toLocal().year ? name : '$name ${m.year}';
    case InsightsPeriod.quarter:
      return page.isCurrent
          ? Templates.insightsLast90
          : fill(Templates.insightsNinetyTo, {
              'date': f.dayMonth(full.end.subtract(const Duration(days: 1))),
            });
  }
}

String _previousName(InsightsPage page) => switch (page.period) {
  InsightsPeriod.week =>
    page.isCurrent ? Templates.prevLastWeek : Templates.prevWeekBefore,
  InsightsPeriod.month =>
    page.isCurrent ? Templates.prevLastMonth : Templates.prevMonthBefore,
  InsightsPeriod.quarter => Templates.prevNinetyBefore,
};

String _datesForBasis(
  InsightsPage page,
  TimeRange full,
  DateTime lastDay,
  Formats f,
) => page.isCurrent
    ? fill(Templates.insightsDatesSoFar, {'start': f.dayMonth(full.start)})
    : fill(Templates.insightsDates, {
        'start': f.dayMonth(full.start),
        'end': f.dayMonth(lastDay),
      });

const _monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// The thirteen weeks of a long-view page, oldest first, each with its
/// time in range and the week page it opens.
List<WeekBar> _weeks(
  GlucoseSeries series,
  InsightsPage page,
  DateTime now,
  TargetRange range,
  Formats f,
) {
  const n = InsightsPeriod.quarterWeeks;
  // The newest week of this page, counted back from the current week.
  final newest = page.back * n;
  return [
    for (var i = n - 1; i >= 0; i--)
      () {
        final week = InsightsPage(InsightsPeriod.week, newest + i);
        final s = GlucoseStats.of(series, week.spanAt(now), range: range);
        final has = s.hasData;
        final v = has ? (s.timeInRanges.inRange * 100).round() : null;
        final monday = week.fullSpanAt(now).start;
        final position = n - 1 - i;
        return WeekBar(
          page: week,
          value: v == null ? '–' : '$v',
          fraction: has ? s.timeInRanges.inRange : null,
          label: position % 3 == 0 || i == 0 ? f.dayMonth(monday) : '',
          semantics: fill(Templates.weekBarSemantics, {
            'date': f.dayMonth(monday),
            'value': v == null ? Templates.noValue : '$v%',
          }),
          current: week.isCurrent,
        );
      }(),
  ];
}

bool _listEq<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

List<MetricValue> _metrics(GlucoseStats stats, GlucoseStats before, Formats f) {
  const none = '–';
  final mean = stats.meanMgdl, gmi = stats.gmiPercent, cv = stats.cvPercent;
  final had = before.hasData;
  String? was(String? value) => !had || value == null
      ? null
      : fill(Templates.tilePrevious, {'value': value});
  final bMean = before.meanMgdl,
      bGmi = before.gmiPercent,
      bCv = before.cvPercent;
  return [
    MetricValue(
      InsightsMetric.average,
      mean == null ? none : f.value(mean),
      Templates.tileAverage,
      previous: was(bMean == null ? null : f.value(bMean)),
    ),
    MetricValue(
      InsightsMetric.gmi,
      gmi == null ? none : gmi.toStringAsFixed(1),
      Templates.tileGmi,
      suffix: gmi == null ? null : '%',
      previous: was(bGmi?.toStringAsFixed(1)),
    ),
    MetricValue(
      InsightsMetric.variability,
      cv == null ? none : '${cv.round()}',
      Templates.tileVariability,
      suffix: cv == null ? null : '%',
      previous: was(bCv == null ? null : '${bCv.round()}'),
    ),
    MetricValue(
      InsightsMetric.wear,
      '${(stats.coverage * 100).round()}',
      Templates.tileWear,
      suffix: '%',
      previous: was('${(before.coverage * 100).round()}'),
    ),
  ];
}

/// Nights (as in [nightOf]) that end inside [span], combined: time in
/// range and average weighted by time, and how many had a low.
String? _overnight(
  GlucoseSeries series,
  TimeRange span,
  DateTime now,
  TargetRange range,
  Formats f,
  Iterable<ActivitySample> samples, {
  bool current = false,
}) {
  var covered = 0;
  var inRange = 0;
  var sum = 0.0;
  var nights = 0;
  var withLows = 0;
  final first = startOfDay(span.start.toLocal());
  for (var i = 0; ; i++) {
    final date = DateTime(first.year, first.month, first.day + i);
    final night = nightOf(date);
    if (night.start.isAfter(now)) break;
    if (night.end.isBefore(span.start) || night.start.isBefore(span.start)) {
      continue;
    }
    final summary = NightSummary.of(series, date, range: range, until: now);
    final s = summary.stats;
    if (s.coverage < InsightThresholds.sampleMinCoverage ||
        s.meanMgdl == null) {
      continue;
    }
    final ms = s.covered.inMilliseconds;
    nights++;
    if (summary.lows.isNotEmpty) withLows++;
    covered += ms;
    inRange += s.timeInBands[GlucoseBand.inRange]!.inMilliseconds;
    sum += s.meanMgdl! * ms;
  }
  if (nights == 0) return null;
  return [
    fill(Templates.overnightBody, {
      'from': f.hourMinute(MetricThresholds.nightStartHour),
      'to': f.hourMinute(MetricThresholds.nightEndHour),
      'nights': f.count(nights, 'night', 'nights'),
      'tir': f.percent(inRange / covered),
      'mean': f.glucose(sum / covered),
    }),
    fill(Templates.overnightLows, {
      'low': f.glucose(range.low),
      'minutes': '${MetricThresholds.lowMinDuration.inMinutes}',
      'count': '$withLows',
    }),
    ?_asleep(series, span, now, range, f, samples, current: current),
  ].join(' ');
}

/// Glucose while asleep, from imported sleep; null without sleep blocks
/// that have readings. A night counts on the page its morning falls in,
/// as the overnight window does; on the [current] page that includes a
/// night still going on.
String? _asleep(
  GlucoseSeries series,
  TimeRange span,
  DateTime now,
  TargetRange range,
  Formats f,
  Iterable<ActivitySample> samples, {
  bool current = false,
}) {
  // A night is one session, however many stages the store wrote it as.
  final inSpan = [
    for (final n in sleepSessions(samples))
      if (n.end.isAfter(span.start) &&
          n.start.isBefore(now) &&
          (current || !n.end.isAfter(span.end)))
        ...n.blocks,
  ];
  final s = SleepGlucose.of(series, inSpan, range: range, until: now);
  if (!s.hasGlucose || s.sessions.isEmpty) return null;
  final nights = s.sessions.length;
  final perNight = Duration(minutes: (s.asleep.inMinutes / nights).round());
  final h = perNight.inHours, m = perNight.inMinutes - h * 60;
  return fill(Templates.sleepBody, {
    'nights': f.count(nights, 'night', 'nights'),
    'asleep': m == 0 ? '$h h' : '$h h $m min',
    'tir': f.percent(s.inRange!),
    'mean': f.glucose(s.meanMgdl!),
  });
}

/// The "What is this?" sheet text for [metric], with the numbers taken
/// from the thresholds so it cannot drift from the code.
InsightText metricInfo(
  InsightsMetric metric, {
  TargetRange range = TargetRange.standard,
  Formats formats = const Formats(),
}) {
  final f = formats;
  final cap = f.duration(MetricThresholds.maxSampleWeight);
  return switch (metric) {
    InsightsMetric.timeInRange => InsightText(
      Templates.infoTirTitle,
      fill(Templates.infoTir, {
        'low': f.glucose(range.low),
        'high': f.glucose(range.high),
        'veryLow': f.glucose(range.veryLow),
        'veryHigh': f.glucose(range.veryHigh),
        'cap': cap,
      }),
    ),
    InsightsMetric.average => const InsightText(
      Templates.infoAverageTitle,
      Templates.infoAverage,
    ),
    InsightsMetric.gmi => InsightText(
      Templates.infoGmiTitle,
      fill(Templates.infoGmi, {
        'intercept': '${MetricThresholds.gmiIntercept}',
        'slope': '${MetricThresholds.gmiSlope}',
      }),
    ),
    InsightsMetric.variability => const InsightText(
      Templates.infoVariabilityTitle,
      Templates.infoVariability,
    ),
    InsightsMetric.wear => InsightText(
      Templates.infoWearTitle,
      fill(Templates.infoWear, {'cap': cap}),
    ),
  };
}
