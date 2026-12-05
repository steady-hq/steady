import 'package:steady_core/steady_core.dart';
import 'package:test/test.dart';

import '../meals/meal_fixtures.dart';
import '../metrics/fixtures.dart';

const _dayMin = 1440;

/// Readings every 5 minutes for day [d] after `day0` (hours [fromHour] to
/// [toHour]), with values by minute of the day.
List<GlucoseReading> dayOf(
  int d,
  double Function(int minuteOfDay) value, {
  int fromHour = 0,
  int toHour = 24,
}) => [
  for (var m = fromHour * 60; m < toHour * 60; m += 5)
    r(d * _dayMin + m, value(m)),
];

double flat(int _) => 100;

/// 200 from 18:00, 100 before.
double highEvenings(int m) => m >= 18 * 60 ? 200 : 100;

/// 100, with a 40-point bump after an 8:00 breakfast (peak at 8:45, back
/// by 10:00).
double breakfastBump(int m) {
  final t = m - 480;
  if (t <= 0 || t >= 120) return 100;
  return t <= 45 ? 100 + 40 * t / 45 : 140 - 40 * (t - 45) / 75;
}

void main() {
  // Noon on the 15th day: the 14 complete days before are days 0 to 13.
  final now = at(14 * _dayMin + 720);
  final period = span(0, 14 * _dayMin);

  group('weekOverWeek', () {
    test('compares the last 7 complete days with the 7 before', () {
      final series = GlucoseSeries.resolve([
        // Last week: above range for the first half of each day.
        for (var d = 0; d < 7; d++) ...dayOf(d, (m) => m < 720 ? 200 : 100),
        for (var d = 7; d < 14; d++) ...dayOf(d, flat),
        // Today so far is not part of either week.
        ...dayOf(14, (_) => 300, toHour: 12),
      ]);
      final i = weekOverWeek(series, now: now)!;
      expect(i.period, period);
      expect(i.lastWeek.timeInRanges.inRange, closeTo(0.5, 1e-9));
      expect(i.lastWeek.meanMgdl, closeTo(150, 1e-9));
      expect(i.thisWeek.timeInRanges.inRange, 1);
      expect(i.thisWeek.meanMgdl, 100);
      expect(i.timeInRangeChange, closeTo(0.5, 1e-9));
      expect(i.meanChangeMgdl, closeTo(-50, 1e-9));
      expect((i.thisWeekDays, i.lastWeekDays), (7, 7));
      expect(i.priority, 80);
    });

    test('needs 3 days with data in each week', () {
      List<GlucoseReading> days(Iterable<int> ds) => [
        for (final d in ds) ...dayOf(d, flat),
      ];
      expect(
        weekOverWeek(GlucoseSeries.resolve(days([0, 1, 2, 7, 8, 9])), now: now),
        isNotNull,
      );
      expect(
        weekOverWeek(GlucoseSeries.resolve(days([0, 1, 7, 8, 9])), now: now),
        isNull,
      );
      expect(
        weekOverWeek(GlucoseSeries.resolve(days([0, 1, 2, 12, 13])), now: now),
        isNull,
      );
      expect(weekOverWeek(GlucoseSeries.empty, now: now), isNull);
    });

    test('a day with data for under 70% of it is not a sample', () {
      final series = GlucoseSeries.resolve([
        for (final d in [0, 1, 2, 7, 8]) ...dayOf(d, flat),
        ...dayOf(9, flat, toHour: 16), // 16 h of 24 = 67%
      ]);
      expect(weekOverWeek(series, now: now), isNull);
      final enough = GlucoseSeries.resolve([
        for (final d in [0, 1, 2, 7, 8]) ...dayOf(d, flat),
        ...dayOf(9, flat, toHour: 17), // 17 h of 24 = 71%
      ]);
      expect(weekOverWeek(enough, now: now)!.thisWeekDays, 3);
    });
  });

  group('hardestDayPart', () {
    test('finds the part of the day with the lowest time in range', () {
      final series = GlucoseSeries.resolve([
        for (var d = 0; d < 14; d++) ...dayOf(d, highEvenings),
      ]);
      final i = hardestDayPart(series, now: now)!;
      expect((i.startHour, i.endHour), (18, 24));
      expect(i.timeInRange, 0);
      expect(i.aboveRange, 1);
      expect(i.belowRange, 0);
      expect(i.overallTimeInRange, closeTo(0.75, 1e-9));
      expect(i.days, 14);
      expect(i.period, period);
    });

    test('reports time below range when that is what lowers a part', () {
      final series = GlucoseSeries.resolve([
        for (var d = 0; d < 14; d++)
          ...dayOf(d, (m) => m < 180 ? 60 : 100), // 00:00 to 03:00 at 60
      ]);
      final i = hardestDayPart(series, now: now)!;
      expect((i.startHour, i.endHour), (0, 6));
      expect(i.timeInRange, closeTo(0.5, 1e-9));
      expect(i.belowRange, closeTo(0.5, 1e-9));
      expect(i.aboveRange, 0);
    });

    test('says nothing when no part stands out by 5 points', () {
      expect(
        hardestDayPart(
          GlucoseSeries.resolve([
            for (var d = 0; d < 14; d++) ...dayOf(d, flat),
          ]),
          now: now,
        ),
        isNull,
      );
      // 15 minutes above range each evening: 95.8% against 99.0% overall.
      expect(
        hardestDayPart(
          GlucoseSeries.resolve([
            for (var d = 0; d < 14; d++)
              ...dayOf(d, (m) => m >= 1200 && m < 1215 ? 200 : 100),
          ]),
          now: now,
        ),
        isNull,
      );
    });

    test('needs 3 days of data for every part of the day', () {
      expect(
        hardestDayPart(
          GlucoseSeries.resolve([
            for (var d = 12; d < 14; d++) ...dayOf(d, highEvenings),
          ]),
          now: now,
        ),
        isNull,
      );
      // Evenings on 14 days, but nights on only 2 of them.
      expect(
        hardestDayPart(
          GlucoseSeries.resolve([
            for (var d = 0; d < 14; d++)
              ...dayOf(d, highEvenings, fromHour: d < 2 ? 0 : 6),
          ]),
          now: now,
        ),
        isNull,
      );
      expect(
        hardestDayPart(
          GlucoseSeries.resolve([
            for (var d = 0; d < 14; d++)
              ...dayOf(d, highEvenings, fromHour: d < 3 ? 0 : 6),
          ]),
          now: now,
        ),
        isNotNull,
      );
    });
  });

  group('sameMeals', () {
    (MealEntry, MealResponse) logged(
      String id,
      int d,
      String title,
      double rise,
    ) => (
      meal(id, d * _dayMin + 480, title: title),
      response(id, d * _dayMin + 480, rise: rise),
    );

    test('groups by title, ignoring case and spacing', () {
      final out = sameMeals([
        logged('a', 1, 'Oatmeal', 20),
        logged('b', 2, '  oatmeal ', 40),
        logged('c', 3, 'OATMEAL  with   berries', 90),
        logged('d', 4, 'Oatmeal', 60),
      ], period);
      expect(out, hasLength(1));
      final i = out.single;
      expect(i.title, 'Oatmeal');
      expect(i.count, 3);
      expect(i.meanRiseMgdl, 40);
      expect((i.minRiseMgdl, i.maxRiseMgdl), (20, 60));
      expect(i.meanPeakMgdl, 140);
      expect(i.period, period);
    });

    test('two of the same meal is not a pattern', () {
      expect(
        sameMeals([
          logged('a', 1, 'Oatmeal', 20),
          logged('b', 2, 'Oatmeal', 40),
          logged('c', 3, 'Toast', 40),
        ], period),
        isEmpty,
      );
    });

    test('meals without a complete response are not counted', () {
      final pending = MealResponse(
        mealId: 'c',
        mealTime: at(3 * _dayMin + 480),
        status: MealResponseStatus.pending,
      );
      expect(
        sameMeals([
          logged('a', 1, 'Oatmeal', 20),
          logged('b', 2, 'Oatmeal', 40),
          (meal('c', 3 * _dayMin + 480, title: 'Oatmeal'), pending),
        ], period),
        isEmpty,
      );
    });

    test('most logged first, at most three', () {
      final out = sameMeals([
        for (final (title, n) in [('A', 3), ('B', 5), ('C', 4), ('D', 3)])
          for (var k = 0; k < n; k++) logged('$title$k', k, title, 30),
      ], period);
      expect(out.map((i) => i.title), ['B', 'C', 'A']);
    });
  });

  group('activeAfter', () {
    final lunch = meal('m', 720);
    ActivityEntry walk(num start, int minutes) => ActivityEntry(
      id: 'w$start',
      time: at(start),
      utcOffset: Duration.zero,
      kind: ActivityKind.walk,
      duration: Duration(minutes: minutes),
    );
    ActivitySample sample(
      ActivitySampleKind kind,
      num from,
      num to,
      double v,
    ) => ActivitySample(start: at(from), end: at(to), kind: kind, value: v);

    test('a logged activity of 10 minutes inside 90 minutes counts', () {
      expect(activeAfter(lunch, activities: [walk(740, 15)]), isTrue);
      expect(activeAfter(lunch, activities: [walk(740, 9)]), isFalse);
      // Started before the meal: 10 minutes of it fall after.
      expect(activeAfter(lunch, activities: [walk(700, 30)]), isTrue);
      // Only 5 minutes fall inside the 90.
      expect(activeAfter(lunch, activities: [walk(805, 30)]), isFalse);
      expect(activeAfter(lunch, activities: [walk(900, 60)]), isFalse);
      expect(activeAfter(lunch), isFalse);
    });

    test('1000 steps inside the 90 minutes count, in proportion', () {
      const steps = ActivitySampleKind.steps;
      expect(
        activeAfter(lunch, samples: [sample(steps, 720, 780, 1500)]),
        isTrue,
      );
      // Half of the hour falls before the meal: 750 steps after it.
      expect(
        activeAfter(lunch, samples: [sample(steps, 690, 750, 1500)]),
        isFalse,
      );
      expect(
        activeAfter(
          lunch,
          samples: [sample(steps, 720, 750, 500), sample(steps, 750, 780, 500)],
        ),
        isTrue,
      );
    });

    test('a recorded workout counts, sleep does not', () {
      expect(
        activeAfter(
          lunch,
          samples: [sample(ActivitySampleKind.workout, 730, 750, 20)],
        ),
        isTrue,
      );
      expect(
        activeAfter(
          lunch,
          samples: [sample(ActivitySampleKind.sleep, 720, 810, 90)],
        ),
        isFalse,
      );
    });
  });

  group('activityAfterMeals', () {
    List<(MealEntry, MealResponse)> meals(List<double> rises, int firstDay) => [
      for (var k = 0; k < rises.length; k++)
        (
          meal('m${firstDay + k}', (firstDay + k) * _dayMin + 1080),
          response(
            'm${firstDay + k}',
            (firstDay + k) * _dayMin + 1080,
            rise: rises[k],
          ),
        ),
    ];
    List<ActivityEntry> walksAfter(Iterable<int> days) => [
      for (final d in days)
        ActivityEntry(
          id: 'w$d',
          time: at(d * _dayMin + 1100),
          utcOffset: Duration.zero,
          kind: ActivityKind.walk,
          duration: const Duration(minutes: 20),
        ),
    ];

    test('averages the rise in each group', () {
      final i = activityAfterMeals(
        [
          ...meals([20, 30, 40], 0),
          ...meals([50, 60, 70], 3),
        ],
        period,
        activities: walksAfter([0, 1, 2]),
      )!;
      expect((i.activeCount, i.restCount), (3, 3));
      expect(i.activeMeanRiseMgdl, 30);
      expect(i.restMeanRiseMgdl, 60);
      expect(i.priority, 78);
    });

    test('needs 3 meals on each side', () {
      final all = [
        ...meals([20, 30, 40], 0),
        ...meals([50, 60, 70], 3),
      ];
      expect(
        activityAfterMeals(all, period, activities: walksAfter([0, 1])),
        isNull,
      );
      expect(
        activityAfterMeals(all, period, activities: walksAfter([0, 1, 2, 3])),
        isNull,
      );
      expect(activityAfterMeals(all, period), isNull);
      expect(activityAfterMeals(const [], period), isNull);
    });
  });

  group('buildInsights', () {
    test('makes no claim from too little data', () {
      expect(buildInsights(series: GlucoseSeries.empty, now: now), isEmpty);
      // Two days of data, two breakfasts, one walk.
      final series = GlucoseSeries.resolve([
        for (var d = 12; d < 14; d++) ...dayOf(d, breakfastBump),
      ]);
      expect(
        buildInsights(
          series: series,
          now: now,
          meals: [
            for (var d = 12; d < 14; d++)
              meal('b$d', d * _dayMin + 480, title: 'Oatmeal'),
          ],
          activities: [
            ActivityEntry(
              id: 'w',
              time: at(12 * _dayMin + 500),
              utcOffset: Duration.zero,
              kind: ActivityKind.walk,
              duration: const Duration(minutes: 30),
            ),
          ],
        ),
        isEmpty,
      );
    });

    test('end to end: every pattern, highest priority first', () {
      // Last week: high evenings, no breakfast bump. This week: both.
      final series = GlucoseSeries.resolve([
        for (var d = 0; d < 14; d++)
          ...dayOf(
            d,
            (m) => m >= 18 * 60 ? 200 : (d >= 7 ? breakfastBump(m) : 100),
          ),
        ...dayOf(14, flat, toHour: 12),
      ]);
      final meals = [
        for (var d = 7; d < 14; d++)
          meal('b$d', d * _dayMin + 480, title: 'Oatmeal'),
        // Today's meal is still pending and is not counted.
        meal('today', 14 * _dayMin + 660, title: 'Oatmeal'),
      ];
      final activities = [
        for (var d = 7; d < 10; d++)
          ActivityEntry(
            id: 'w$d',
            time: at(d * _dayMin + 500),
            utcOffset: Duration.zero,
            kind: ActivityKind.walk,
            duration: const Duration(minutes: 30),
          ),
      ];
      final out = buildInsights(
        series: series,
        now: now,
        meals: meals,
        activities: activities,
      );
      expect(out.map((i) => i.runtimeType), [
        DayPartInsight,
        WeekOverWeekInsight,
        ActivityAfterMealInsight,
        SameMealInsight,
      ]);
      for (var k = 1; k < out.length; k++) {
        expect(out[k].priority, lessThanOrEqualTo(out[k - 1].priority));
      }
      final same = out.whereType<SameMealInsight>().single;
      expect(same.count, 7);
      expect(same.meanRiseMgdl, closeTo(40, 1e-9));
      final activity = out.whereType<ActivityAfterMealInsight>().single;
      expect((activity.activeCount, activity.restCount), (3, 4));
      expect(activity.activeMeanRiseMgdl, closeTo(40, 1e-9));
      expect(activity.restMeanRiseMgdl, closeTo(40, 1e-9));
    });

    test('a shorter period only looks at its own days and meals', () {
      final series = GlucoseSeries.resolve([
        for (var d = 0; d < 14; d++) ...dayOf(d, breakfastBump),
      ]);
      final meals = [
        for (var d = 0; d < 14; d += 3)
          meal('b$d', d * _dayMin + 480, title: 'Oatmeal'),
      ];
      // Days 0, 3, 6, 9, 12 have the meal: 5 in 14 days, 2 in the last 7.
      expect(
        buildInsights(
          series: series,
          now: now,
          meals: meals,
        ).whereType<SameMealInsight>().single.count,
        5,
      );
      expect(
        buildInsights(
          series: series,
          now: now,
          meals: meals,
          days: 7,
        ).whereType<SameMealInsight>(),
        isEmpty,
      );
    });
  });
}
