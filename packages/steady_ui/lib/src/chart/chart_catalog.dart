import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../gallery.dart';
import '../models/ui_models.dart';
import 'glucose_chart.dart';

/// Sample charts for the gallery and the golden tests. The data is made up
/// from a fixed formula, so it is the same on every run.

// Local wall-clock times, so the samples look the same in every time zone.
final _day = DateTime(2026, 11, 30);

DateTime _at(int hour, [int minute = 0]) =>
    DateTime(_day.year, _day.month, _day.day, hour, minute);

/// A bump that rises for [rise] minutes after [startMin] and settles over
/// about three times as long.
double _bump(double minute, double startMin, double height, double rise) {
  final t = (minute - startMin) / rise;
  if (t <= 0) return 0;
  return height * t * math.exp(1 - t);
}

double _sampleDay(double minute, {double scale = 1, double base = 104}) =>
    base +
    6 * math.sin(minute / 97) +
    scale *
        (_bump(minute, 7 * 60 + 35, 90, 45) +
            _bump(minute, 12 * 60 + 45, 50, 50) +
            _bump(minute, 19 * 60 + 10, 66, 55) -
            _bump(minute, 3 * 60 + 20, 12, 60));

/// One reading every [step] minutes from [from] to [to] (minutes of the
/// day), leaving out [gaps].
ChartSeries _series(
  int from,
  int to, {
  int step = 5,
  double Function(double minute) value = _sampleDay,
  List<(int, int)> gaps = const [],
  int liveFrom = 1 << 30,
}) {
  final segments = <List<ChartPoint>>[];
  var current = <ChartPoint>[];
  int? previous;
  for (var m = from; m <= to; m += m >= liveFrom ? 1 : step) {
    if (gaps.any((g) => m > g.$1 && m < g.$2)) continue;
    if (previous != null && m - previous > 20 && current.isNotEmpty) {
      segments.add(current);
      current = [];
    }
    previous = m;
    current.add(
      ChartPoint(
        time: _day.add(Duration(minutes: m)),
        mgdl: value(m.toDouble()).roundToDouble(),
        kind: m >= liveFrom ? SampleKind.live : SampleKind.history,
      ),
    );
  }
  if (current.isNotEmpty) segments.add(current);
  return ChartSeries(segments);
}

/// History up to 09:00 and live readings from 09:22: the history has not
/// caught up yet, so a dashed bridge joins the two.
ChartSeries _catchUp() {
  final history = _series(6 * 60 + 25, 9 * 60).segments.single;
  final live = _series(
    9 * 60 + 22,
    9 * 60 + 25,
    liveFrom: 9 * 60 + 22,
  ).segments.single;
  return ChartSeries([history, live], bridges: [(history.last, live.first)]);
}

String _two(int n) => n.toString().padLeft(2, '0');

/// Labels for sample data in mg/dL with a 24-hour clock.
GlucoseChartLabels sampleChartLabels(String summary) => GlucoseChartLabels(
  value: (mgdl) => mgdl.round().toString(),
  time: (t) {
    final l = t.toLocal();
    return '${_two(l.hour)}:${_two(l.minute)}';
  },
  summary: summary,
);

final _meals = [
  ChartEvent(
    id: 'breakfast',
    time: _at(7, 35),
    kind: EventKind.meal,
    label: 'Oatmeal',
  ),
  ChartEvent(
    id: 'lunch',
    time: _at(12, 45),
    kind: EventKind.meal,
    label: 'Lunch',
  ),
  ChartEvent(
    id: 'walk',
    time: _at(13, 30),
    end: _at(14, 5),
    kind: EventKind.activity,
    label: 'Walk',
  ),
  ChartEvent(
    id: 'dinner',
    time: _at(19, 10),
    kind: EventKind.meal,
    label: 'Dinner',
  ),
];

Widget _frame(Widget chart) => SizedBox(height: 220, child: chart);

final List<CatalogEntry> chartCatalog = [
  CatalogEntry(
    'glucose_chart_3h',
    (_) => _frame(
      GlucoseChart(
        series: _series(6 * 60 + 25, 9 * 60 + 25, liveFrom: 8 * 60 + 25),
        window: TimeWindow(_at(6, 30), _at(9, 30)),
        now: _at(9, 26),
        events: _meals,
        spikes: [
          SpikeSpan(
            id: 'breakfast',
            start: _at(7, 35),
            end: _at(9, 20),
            baseline: 108,
            peak: 187,
          ),
        ],
        labels: sampleChartLabels(
          'Glucose, last 3 hours. Now 124, falling. Peak 187 at 08:20.',
        ),
      ),
    ),
    height: 244,
  ),
  CatalogEntry(
    'glucose_chart_catch_up',
    (_) => _frame(
      GlucoseChart(
        series: _catchUp(),
        window: TimeWindow(_at(6, 30), _at(9, 30)),
        now: _at(9, 26),
        events: _meals,
        labels: sampleChartLabels(
          'Glucose, last 3 hours. Now 124, falling. Peak 187 at 08:20.',
        ),
      ),
    ),
    height: 244,
  ),
  CatalogEntry(
    'glucose_chart_12h',
    (_) => _frame(
      GlucoseChart(
        series: _series(8 * 60 - 5, 20 * 60),
        window: TimeWindow(_at(8), _at(20)),
        now: _at(20, 1),
        events: _meals,
        labels: sampleChartLabels(
          'Glucose, last 12 hours. Now 157, rising. Peak 187 at 08:20.',
        ),
      ),
    ),
    height: 244,
  ),
  CatalogEntry(
    'glucose_chart_day',
    (_) => _frame(
      GlucoseChart(
        series: _series(0, 24 * 60),
        window: TimeWindow(_at(0), _at(24)),
        density: GlucoseChartDensity.compact,
        events: _meals,
        labels: sampleChartLabels(
          'Glucose, Monday 30 November. Peak 187 at 08:20.',
        ),
      ),
    ),
    height: 244,
  ),
  CatalogEntry(
    'glucose_chart_gap',
    (_) => _frame(
      GlucoseChart(
        series: _series(
          0,
          24 * 60,
          gaps: const [(9 * 60 + 40, 11 * 60 + 30), (16 * 60, 16 * 60 + 50)],
        ),
        window: TimeWindow(_at(0), _at(24)),
        density: GlucoseChartDensity.compact,
        events: _meals,
        labels: sampleChartLabels(
          'Glucose, Monday 30 November, with two gaps. Peak 187 at 08:20.',
        ),
      ),
    ),
    height: 244,
  ),
  CatalogEntry(
    'glucose_chart_low',
    (_) => _frame(
      GlucoseChart(
        series: _series(
          0,
          12 * 60,
          value: (m) =>
              _sampleDay(m, scale: 0.5, base: 92) -
              _bump(m, 2 * 60 + 30, 44, 70),
        ),
        window: TimeWindow(_at(0), _at(12)),
        now: _at(12, 2),
        labels: sampleChartLabels(
          'Glucose, last 12 hours. Now 97, steady. Lowest 52 at 03:40.',
        ),
      ),
    ),
    height: 244,
  ),
  CatalogEntry(
    'glucose_chart_very_high',
    (_) => _frame(
      GlucoseChart(
        series: _series(
          8 * 60 - 5,
          20 * 60,
          value: (m) => _sampleDay(m, scale: 2.3, base: 150),
        ),
        window: TimeWindow(_at(8), _at(20)),
        now: _at(20, 1),
        events: _meals,
        labels: sampleChartLabels(
          'Glucose, last 12 hours. Now 270, rising. Peak 343 at 08:20.',
        ),
      ),
    ),
    height: 244,
  ),
  CatalogEntry(
    'glucose_chart_empty',
    (_) => _frame(
      GlucoseChart(
        series: ChartSeries.empty,
        window: TimeWindow(_at(8), _at(20)),
        now: _at(20),
        labels: sampleChartLabels('Glucose, last 12 hours. No readings yet.'),
      ),
    ),
    height: 244,
  ),
  CatalogEntry(
    'glucose_chart_stale',
    (_) => _frame(
      GlucoseChart(
        series: _series(8 * 60 - 5, 18 * 60 + 50),
        window: TimeWindow(_at(8), _at(20)),
        now: _at(19, 30),
        events: _meals.take(3).toList(),
        labels: sampleChartLabels(
          'Glucose, last 12 hours. Last updated 40 minutes ago.',
        ),
      ),
    ),
    height: 244,
  ),
];
