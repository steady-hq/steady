import 'package:steady_core/steady_core.dart';
import 'package:steady_features/steady_features.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

InsightsView compute(
  GlucoseSeries series, {
  InsightsPage page = lastWeek,
  AppSettings settings = const AppSettings(),
  bool use24h = true,
}) => InsightsView.compute(
  series: series,
  page: page,
  now: now,
  settings: settings,
  use24h: use24h,
);

/// 23 to 29 Nov 2026: the last full week before [now].
const lastWeek = InsightsPage(InsightsPeriod.week, 1);

/// Every string a view shows, for the wording scan.
List<String> strings(InsightsView v) => [
  v.title,
  v.dates,
  v.earlierLabel,
  v.laterLabel,
  ?v.comparison,
  v.timeInRangeValue,
  v.rangeCaption,
  ?v.rangeGoal,
  v.timeInRangeSemantics,
  ...v.legend,
  for (final m in v.metrics) ...[m.label, m.value, ?m.previous],
  for (final w in v.weeks) ...[w.label, w.semantics],
  ?v.earlyEstimate,
  v.agpSemantics,
  ?v.overnight,
  for (final p in v.patterns) ...[p.title, p.body],
  v.basis,
  v.footer,
  for (final m in InsightsMetric.values) ...[v.info(m).title, v.info(m).body],
];

void main() {
  group('the target range setting', () {
    // Half the time at 100, half at 160 mg/dL.
    final series = days(14, value: (t) => t.hour < 12 ? 100 : 160);

    test('standard counts 160 in range and shows the consensus goal', () {
      final v = compute(series);
      expect(v.timeInRangeValue, '100');
      expect(v.rangeGoal, 'Published goal for this range: over 70%');
    });

    test('tight counts 160 above range and has no goal', () {
      final v = compute(
        series,
        settings: AppSettings(
          targetRange: RangePreset.tight.range!,
          rangePreset: RangePreset.tight,
        ),
      );
      expect(v.timeInRangeValue, '50');
      expect(v.rangeCaption, 'in range 70 to 140 mg/dL');
      expect(v.legend, contains('High 50%'));
      expect(v.agpBandLabels, ('70', '140'));
      expect(v.rangeGoal, isNull);
    });

    test('older adults shows its own goal', () {
      final v = compute(
        series,
        settings: const AppSettings(rangePreset: RangePreset.olderOrHighRisk),
      );
      expect(v.rangeGoal, 'Published goal for this range: over 50%');
    });

    test('a custom very high line moves the very high share', () {
      final v = compute(
        days(14, value: (t) => t.hour < 12 ? 100 : 230),
        settings: const AppSettings(
          targetRange: TargetRange(veryHigh: 220),
          rangePreset: RangePreset.custom,
        ),
      );
      expect(v.legend, contains('Very high 50%'));
    });
  });

  group('a steady week at 100 mg/dL', () {
    final v = compute(days(14));

    test('time in range and legend', () {
      expect(v.hasData, isTrue);
      expect(v.timeInRangeValue, '100');
      expect(v.rangeCaption, 'in range 70 to 180 mg/dL');
      expect(v.timeInRangeSemantics, '100% in range, 70 to 180 mg/dL');
      expect(v.legend, ['Very low 0%', 'Low 0%', 'High 0%', 'Very high 0%']);
      expect(v.timeInRange.inRange, 1);
    });

    test('metric strip', () {
      expect(v.metrics.map((m) => m.toString()), [
        'Average: 100 (was 100)',
        'GMI: 5.7% (was 5.7)',
        'Variability: 0% (was 0)',
        'Sensor data: 100% (was 94)',
      ]);
    });

    test('a week never carries the early-estimate line', () {
      expect(v.earlyEstimate, isNull);
    });

    test('typical day has a bucket for every 15 minutes', () {
      expect(v.agp, hasLength(96));
      expect(v.hasAgp, isTrue);
      expect(v.agp.every((b) => b.p50 == 100), isTrue);
      expect(v.agpTimeLabels, ['00:00', '12:00', '24:00']);
      expect(v.agpBandLabels, ('70', '180'));
    });

    test('overnight combines the nights of the period', () {
      expect(
        v.overnight,
        'From 00:00 to 06:00, over 7 nights: time in range 100%, average '
        'glucose 100 mg/dL. Nights with time below 70 mg/dL for 15 min or '
        'longer: 0.',
      );
    });

    test('imported sleep adds the glucose while asleep', () {
      final nights = [
        for (var d = 2; d <= 4; d++)
          ActivitySample(
            start: DateTime(now.year, now.month, now.day - d, 23),
            end: DateTime(now.year, now.month, now.day - d + 1, 6),
            kind: ActivitySampleKind.sleep,
            value: 400,
          ),
      ];
      final withSleep = InsightsView.compute(
        series: days(14),
        page: lastWeek,
        now: now,
        samples: nights,
      );
      expect(
        withSleep.overnight,
        endsWith(
          'Sleep data for 3 nights, 6 h 40 min asleep on average. While '
          'asleep: time in range 100%, average glucose 100 mg/dL.',
        ),
      );
    });

    test('a night counts on the page its morning falls in', () {
      // Sunday 29 Nov 23:00 to Monday 30 Nov 06:00.
      final night = [
        ActivitySample(
          start: DateTime(2026, 11, 29, 23),
          end: DateTime(2026, 11, 30, 6),
          kind: ActivitySampleKind.sleep,
          value: 420,
        ),
      ];
      InsightsView on(InsightsPage page) => InsightsView.compute(
        series: days(14),
        page: page,
        now: now,
        samples: night,
      );
      expect(
        on(const InsightsPage(InsightsPeriod.week)).overnight,
        contains('Sleep data for 1 night'),
      );
      expect(on(lastWeek).overnight, isNot(contains('Sleep data')));
    });

    test('a night written as many short stages counts as one night', () {
      final stages = [
        for (var d = 2; d <= 3; d++) ...[
          ActivitySample(
            start: DateTime(now.year, now.month, now.day - d, 23),
            end: DateTime(now.year, now.month, now.day - d + 1, 2),
            kind: ActivitySampleKind.sleep,
            value: 180,
          ),
          ActivitySample(
            start: DateTime(now.year, now.month, now.day - d + 1, 2, 10),
            end: DateTime(now.year, now.month, now.day - d + 1, 6, 10),
            kind: ActivitySampleKind.sleep,
            value: 240,
          ),
        ],
      ];
      final v = InsightsView.compute(
        series: days(14),
        page: lastWeek,
        now: now,
        samples: stages,
      );
      expect(v.overnight, contains('Sleep data for 2 nights, 7 h asleep'));
    });

    test('basis and footer', () {
      expect(v.basis, 'Based on sensor data from 23 Nov to 29 Nov.');
      expect(v.footer, Templates.footer);
    });
  });

  group('early estimate', () {
    test('a few days of this month are an early estimate; a week never', () {
      expect(
        compute(
          days(14),
          page: const InsightsPage(InsightsPeriod.month),
        ).earlyEstimate,
        InsightCopy().earlyEstimate,
      );
      expect(
        compute(
          days(14),
          page: const InsightsPage(InsightsPeriod.week),
        ).earlyEstimate,
        isNull,
      );
    });

    test('90 days with 14 days of data is an early estimate', () {
      final v = compute(
        days(14),
        page: const InsightsPage(InsightsPeriod.quarter),
      );
      expect(v.earlyEstimate, isNotNull);
      expect(v.basis, 'Based on sensor data from 7 Sep to today.');
    });

    test('a full month is not', () {
      expect(
        compute(
          days(70),
          page: const InsightsPage(InsightsPeriod.month, 1),
        ).earlyEstimate,
        isNull,
      );
    });
  });

  test('no readings: dashes, no estimate, no patterns', () {
    final v = compute(GlucoseSeries.empty);
    expect(v.hasData, isFalse);
    expect(v.timeInRangeValue, '–');
    expect(v.legend, everyElement(endsWith('–')));
    expect(v.metrics.map((m) => m.value), ['–', '–', '–', '0']);
    expect(v.earlyEstimate, isNull);
    expect(v.hasAgp, isFalse);
    expect(v.overnight, isNull);
    expect(v.patterns, isEmpty);
    expect(v.basis, 'No sensor readings from 23 Nov to 29 Nov.');
  });

  test('half high, half in range', () {
    // Alternating hours: even hours at 200, odd at 100.
    final v = compute(days(14, value: (t) => t.hour.isEven ? 200 : 100));
    expect(v.timeInRangeValue, '50');
    expect(v.legend, ['Very low 0%', 'Low 0%', 'High 50%', 'Very high 0%']);
    expect(v.metrics.first.value, '150');
  });

  test('lows at night are counted per night', () {
    // 02:00 to 02:30 at 60 mg/dL on every night.
    final v = compute(
      days(14, value: (t) => t.hour == 2 && t.minute < 30 ? 60 : 110),
    );
    expect(v.overnight, contains('for 15 min or longer: 7.'));
    expect(v.legend[1], isNot('Low 0%'));
  });

  test('mmol/L and a 12-hour clock', () {
    final v = compute(
      days(14),
      settings: const AppSettings(unit: GlucoseUnit.mmol),
      use24h: false,
    );
    expect(v.rangeCaption, 'in range 3.9 to 10.0 mmol/L');
    expect(v.metrics.first.value, '5.5');
    expect(v.agpBandLabels, ('3.9', '10.0'));
    expect(v.agpTimeLabels, ['12:00 AM', '12:00 PM', '12:00 AM']);
    expect(v.overnight, contains('From 12:00 AM to 6:00 AM'));
    expect(v.info(InsightsMetric.timeInRange).body, contains('3.9 mmol/L'));
  });

  test('a custom target range moves the bands', () {
    final v = compute(
      days(14, value: (_) => 150),
      settings: const AppSettings(targetRange: TargetRange(low: 70, high: 140)),
    );
    expect(v.timeInRangeValue, '0');
    expect(v.rangeCaption, 'in range 70 to 140 mg/dL');
  });

  test('a time of day with less time in range shows as a pattern', () {
    final v = compute(days(15, value: (t) => t.hour >= 18 ? 230 : 110));
    expect(v.patterns.map((p) => p.title), contains(Templates.dayPartTitle));
  });

  test('every "What is this?" sheet has a title and body', () {
    for (final m in InsightsMetric.values) {
      final info = metricInfo(m);
      expect(info.title, isNotEmpty);
      expect(info.body, isNotEmpty);
    }
    expect(
      metricInfo(InsightsMetric.gmi).body,
      contains('The formula: 3.31 + 0.02392 x'),
    );
    // Plain meaning first, the term after it.
    final cv = metricInfo(InsightsMetric.variability).body;
    expect(cv, startsWith('How much your readings moved'));
    expect(cv, contains('coefficient of variation (CV)'));
    expect(metricInfo(InsightsMetric.gmi).body, contains('not a lab test'));
  });

  test('nothing the screen says breaks the wording rules', () {
    for (final v in [
      compute(days(15, value: (t) => t.hour >= 18 ? 230 : 110)),
      compute(
        GlucoseSeries.empty,
        page: const InsightsPage(InsightsPeriod.week),
      ),
      compute(
        days(100, value: (t) => t.day.isEven ? 190 : 110),
        page: const InsightsPage(InsightsPeriod.quarter),
      ),
      compute(
        days(5, value: (t) => t.hour == 2 ? 50 : 120),
        settings: const AppSettings(unit: GlucoseUnit.mmol),
        use24h: false,
      ),
    ]) {
      for (final s in strings(v)) {
        expect(findForbiddenWording(s), isEmpty, reason: s);
      }
    }
  });

  test('same inputs give an equal view', () {
    expect(compute(days(14)), compute(days(14)));
    expect(
      compute(days(14)),
      isNot(compute(days(14), page: const InsightsPage(InsightsPeriod.week))),
    );
  });

  group('pages', () {
    String title(InsightsPeriod p, [int back = 0]) =>
        compute(GlucoseSeries.empty, page: InsightsPage(p, back)).title;
    String dates(InsightsPeriod p, [int back = 0]) =>
        compute(GlucoseSeries.empty, page: InsightsPage(p, back)).dates;

    test('weeks', () {
      expect(title(InsightsPeriod.week), 'This week');
      expect(dates(InsightsPeriod.week), '30 Nov to today');
      expect(title(InsightsPeriod.week, 1), 'Last week');
      expect(dates(InsightsPeriod.week, 1), '23 Nov to 29 Nov');
      expect(title(InsightsPeriod.week, 2), 'Week of 16 Nov');
    });

    test('months, with the year once it is not this one', () {
      expect(title(InsightsPeriod.month), 'November');
      expect(dates(InsightsPeriod.month), '1 Nov to today');
      expect(title(InsightsPeriod.month, 1), 'October');
      expect(dates(InsightsPeriod.month, 1), '1 Oct to 31 Oct');
      expect(title(InsightsPeriod.month, 11), 'December 2025');
    });

    test('90 days are thirteen weeks ending with this one', () {
      expect(title(InsightsPeriod.quarter), 'Last 90 days');
      expect(dates(InsightsPeriod.quarter), '7 Sep to today');
      expect(title(InsightsPeriod.quarter, 1), '90 days to 6 Sep');
    });

    test('arrow labels name the period', () {
      final v = compute(GlucoseSeries.empty);
      expect(v.earlierLabel, 'Previous week');
      expect(v.laterLabel, 'Next week');
      final q = compute(
        GlucoseSeries.empty,
        page: const InsightsPage(InsightsPeriod.quarter),
      );
      expect(q.earlierLabel, 'Previous 90 days');
    });
  });

  group('against the period before', () {
    // Before 23 Nov: even hours at 200 (half in range); after: all 100.
    final better = days(
      21,
      value: (t) =>
          t.isBefore(DateTime(2026, 11, 23)) && t.hour.isEven ? 200 : 100,
    );

    test('up, in whole points, with the earlier figure', () {
      final v = compute(better);
      expect(v.comparison, 'Up 50 points from the week before (50%)');
      expect(v.change, RangeChange.up);
    });

    test('the current page compares with last week', () {
      final v = compute(
        days(14, value: (t) => t.isBefore(DateTime(2026, 11, 30)) ? 100 : 200),
        page: const InsightsPage(InsightsPeriod.week),
      );
      expect(v.comparison, 'Down 100 points from last week (100%)');
      expect(v.change, RangeChange.down);
    });

    test('same', () {
      final v = compute(days(21));
      expect(v.comparison, 'Same as the week before (100%)');
      expect(v.change, RangeChange.same);
    });

    test('a single point is singular', () {
      // One hour at 200 in the week before: 167 of 168 hours in range.
      final v = compute(
        days(
          21,
          value: (t) =>
              t.isBefore(DateTime(2026, 11, 23)) && t.day == 20 && t.hour == 3
              ? 200
              : 100,
        ),
      );
      expect(v.comparison, 'Up 1 point from the week before (99%)');
    });

    test('nothing to compare without readings before', () {
      final v = compute(days(7, until: DateTime(2026, 11, 30)));
      expect(v.comparison, isNull);
      expect(v.change, isNull);
      expect(v.metrics.map((m) => m.previous), everyElement(isNull));
    });

    test('each number carries the earlier one', () {
      final v = compute(better);
      expect(v.metrics.map((m) => m.previous), [
        'was 150',
        'was 6.9',
        'was 33',
        'was 100',
      ]);
    });

    test('the page itself replaces the week-over-week pattern', () {
      final v = compute(better);
      expect(
        v.patterns.map((p) => p.title),
        isNot(contains(Templates.weekTitle)),
      );
    });
  });

  group('week by week on the 90-day page', () {
    final v = compute(
      days(14),
      page: const InsightsPage(InsightsPeriod.quarter),
    );

    test('thirteen weeks, oldest first, ending with this one', () {
      expect(v.weeks, hasLength(13));
      expect(v.weeks.first.page, const InsightsPage(InsightsPeriod.week, 12));
      expect(v.weeks.last.page, const InsightsPage(InsightsPeriod.week));
      expect(v.weeks.last.current, isTrue);
      expect(v.weeks.where((w) => w.current), hasLength(1));
    });

    test('weeks without readings have no bar', () {
      expect(v.weeks.first.fraction, isNull);
      expect(v.weeks.first.value, '–');
      expect(v.weeks.first.semantics, 'Week of 7 Sep: no readings');
      expect(v.weeks[11].value, '100');
      expect(v.weeks[11].fraction, 1);
      expect(v.weeks[11].semantics, 'Week of 23 Nov: 100%');
    });

    test('every third week and the last are labelled', () {
      expect(v.weeks.map((w) => w.label), [
        '7 Sep', '', '', '28 Sep', '', '', '19 Oct', //
        '', '', '9 Nov', '', '', '30 Nov',
      ]);
    });

    test('an earlier 90 days shows its own weeks', () {
      final q = compute(
        days(14),
        page: const InsightsPage(InsightsPeriod.quarter, 1),
      );
      expect(q.weeks.last.page, const InsightsPage(InsightsPeriod.week, 13));
      expect(q.weeks.any((w) => w.current), isFalse);
    });

    test('other pages have none', () {
      expect(compute(days(14)).weeks, isEmpty);
    });
  });
}
