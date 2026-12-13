import 'package:steady_core/steady_core.dart';
import 'package:steady_features/steady_features.dart';
import 'package:test/test.dart';

import 'samples.dart';

void main() {
  const mgdl = InsightCopy();
  const mmol = InsightCopy(Formats(unit: GlucoseUnit.mmol, use24h: false));

  test('the day score basis is in whole hours, 24 h only for a full day', () {
    String basis(int minutes) => mgdl.scoreBasis(Duration(minutes: minutes));
    expect(basis(130), 'from 2 h of readings');
    expect(basis(400), 'from 7 h of readings');
    // A short gap never reads as the whole day.
    expect(basis(24 * 60 - 20), 'from 23 h of readings');
    expect(basis(24 * 60), 'from 24 h of readings');
  });

  group('meal', () {
    test('a spike that came back, in mg/dL', () {
      expect(mgdl.mealLabel(spikeMeal), 'Spike');
      expect(
        mgdl.meal(spikeMeal, title: 'Lunch'),
        'After Lunch at 12:30 you rose 62 mg/dL, from 110 mg/dL to 172 mg/dL '
        'at 13:15. You were back near 110 mg/dL by 14:40. '
        '2 h after the meal: 121 mg/dL.',
      );
    });

    test('the same meal in mmol/L with a 12-hour clock', () {
      expect(
        mmol.meal(spikeMeal, title: 'Lunch'),
        'After Lunch at 12:30 PM you rose 3.4 mmol/L, from 6.1 mmol/L to '
        '9.5 mmol/L at 1:15 PM. You were back near 6.1 mmol/L by 2:40 PM. '
        '2 h after the meal: 6.7 mmol/L.',
      );
    });

    test('a small bump that did not come back, with a second meal', () {
      expect(mgdl.mealLabel(bumpMeal), 'Small bump');
      expect(
        mgdl.meal(bumpMeal, title: ' '),
        'After the meal at 12:30 you rose 45 mg/dL, from 100 mg/dL to '
        '145 mg/dL at 13:30. Glucose was not back near 100 mg/dL within 3 h. '
        'Another meal was logged within 3 h, so this curve reflects both.',
      );
    });

    test('steady', () {
      expect(mgdl.mealLabel(steadyMeal), 'Steady');
      expect(
        mgdl.meal(steadyMeal, title: 'Eggs'),
        'After Eggs at 12:30 glucose stayed within 12 mg/dL of 104 mg/dL. '
        '2 h after the meal: 106 mg/dL.',
      );
      expect(
        mmol.meal(steadyMeal, title: 'Eggs'),
        'After Eggs at 12:30 PM glucose stayed within 0.7 mmol/L of '
        '5.8 mmol/L. 2 h after the meal: 5.9 mmol/L.',
      );
    });

    test('pending, with and without a peak so far', () {
      expect(mgdl.mealLabel(pendingMeal), 'In progress');
      expect(
        mgdl.meal(pendingMeal, title: 'Lunch'),
        'Highest so far: 150 mg/dL at 13:00. The view completes at 15:30.',
      );
      expect(
        mgdl.meal(justLoggedMeal, title: 'Lunch'),
        'Readings for this meal are still coming in. The view completes at '
        '15:30.',
      );
    });

    test('not enough data', () {
      expect(mgdl.mealLabel(noDataMeal), 'Not enough data');
      expect(
        mgdl.meal(noDataMeal, title: 'Lunch'),
        'There were not enough sensor readings around 12:30 to describe '
        'this meal.',
      );
    });
  });

  test('unlogged rise prompt', () {
    expect(
      mgdl.unloggedRise(sampleRise),
      'Glucose rose 48 mg/dL between 10:00 and 10:40. Was there a meal?',
    );
    expect(
      mmol.unloggedRise(sampleRise),
      'Glucose rose 2.7 mmol/L between 10:00 AM and 10:40 AM. '
      'Was there a meal?',
    );
    expect(mgdl.unloggedRiseAction, 'Tag a meal');
  });

  group('score parts', () {
    test('three parts with their points', () {
      expect(mgdl.scoreParts(scoreWithMeals), const [
        LabeledValue('Time in range', '80%', note: '48 of 60'),
        LabeledValue('Steadiness', '60%', note: '15 of 25'),
        LabeledValue(
          'Meals at or under 180 mg/dL after 2 h',
          '2 of 3',
          note: '10 of 15',
        ),
      ]);
      expect(
        mmol.scoreParts(scoreWithMeals).last.label,
        'Meals at or under 10.0 mmol/L after 2 h',
      );
    });

    test('two parts on a day without meals', () {
      expect(mgdl.scoreParts(scoreNoMeals), const [
        LabeledValue('Time in range', '80%', note: '56 of 71'),
        LabeledValue('Steadiness', '60%', note: '18 of 29'),
      ]);
    });

    test('no score yet', () {
      expect(
        mgdl.scoreUnavailable,
        'A day score appears once there are 2 h of sensor readings.',
      );
    });
  });

  group('insights', () {
    test('week over week', () {
      final text = mgdl.insight(weekInsight);
      expect(text.title, 'Last 7 days and the 7 before');
      expect(
        text.body,
        'Time in range was 100% over the last 7 days and 50% over the 7 days '
        'before. Average glucose was 100 mg/dL and 150 mg/dL.',
      );
      expect(
        mmol.insight(weekInsight).body,
        contains('Average glucose was 5.5 mmol/L and 8.3 mmol/L.'),
      );
    });

    test('time of day', () {
      expect(
        mgdl.insight(dayPartInsight),
        const InsightText(
          'Time of day',
          'Over the last 14 days, time in range was lowest between 18:00 and '
              '24:00: 55%, against 78% across the whole day. '
              'Above range in those hours: 45%.',
        ),
      );
      expect(
        mmol.insight(dayPartInsight).body,
        contains('between 6:00 PM and 12:00 AM'),
      );
      expect(
        mgdl.insight(nightPartInsight).body,
        'Over the last 14 days, time in range was lowest between 00:00 and '
        '06:00: 50%, against 88% across the whole day. '
        'Below range in those hours: 50%.',
      );
    });

    test('same meal', () {
      expect(
        mgdl.insight(sameMealInsight),
        const InsightText(
          'Oatmeal, 4 times',
          'The rise after Oatmeal ranged from 22 to 58 mg/dL and was '
              '41 mg/dL on average. The average peak was 149 mg/dL.',
        ),
      );
      expect(
        mmol.insight(sameMealInsight).body,
        'The rise after Oatmeal ranged from 1.2 to 3.2 mmol/L and was '
        '2.3 mmol/L on average. The average peak was 8.3 mmol/L.',
      );
    });

    test('activity after meals', () {
      expect(
        mgdl.insight(activityInsight),
        const InsightText(
          'Meals and activity',
          'After the 5 meals followed by activity within 1 h 30 min, the '
              'average rise was 38 mg/dL. After the 9 meals without, it was '
              '55 mg/dL.',
        ),
      );
    });
  });

  group('methodology', () {
    test('states every threshold, read from the constants', () {
      final text = mgdl.methodology().map((s) => s.body).join('\n');
      for (final fact in [
        'up to 15 min',
        'from 70 mg/dL to 180 mg/dL',
        'under 54 mg/dL',
        'over 250 mg/dL',
        'GMI (%) = ${MetricThresholds.gmiIntercept} + '
            '${MetricThresholds.gmiSlope} x average glucose in mg/dL',
        'covers ${MetricThresholds.sufficientPeriod.inDays} days',
        'at least 30 mg/dL over the lowest reading of the 1 h 30 min before',
        'under 70 mg/dL lasting 15 min or longer',
        'from 00:00 to 06:00',
        'from 45 min before it started',
        'in the 30 min before the meal',
        'covers the 3 h after it',
        'sensor data for 70% of that time',
        'within 10 mg/dL of the starting level',
        'Steady: a rise under 30 mg/dL.',
        'Spike: a rise over 60 mg/dL, or a rise of 30 mg/dL or more that '
            'peaks above 180 mg/dL.',
        'time in range (60% of the score)',
        'steadiness (25%)',
        'CV divided by 50%',
        '2 h later (15%)',
        'needs 2 h of sensor readings',
        'at least ${InsightThresholds.minSamples} entries',
        'over 7 days each',
        '6-hour parts',
        'at least 5 points under',
        'within 1 h 30 min of it',
        'workout of 10 min or longer, or 1000 steps',
        'they do not show what caused it',
      ]) {
        expect(text, contains(fact));
      }
      expect(mgdl.methodology().map((s) => s.title), [
        'Time in range',
        'Average, GMI and variability',
        'Rises, lows and nights',
        'Meal views',
        'Day score',
        'Patterns',
      ]);
    });

    test('follows the unit and the target range', () {
      final text = mmol
          .methodology(range: TargetRange.standard.copyWith(high: 160))
          .map((s) => s.body)
          .join('\n');
      expect(text, contains('from 3.9 mmol/L to 8.9 mmol/L'));
      expect(text, contains('peaks above 8.9 mmol/L'));
      expect(text, contains('a rise under 1.7 mmol/L'));
      expect(text, contains('from 12:00 AM to 6:00 AM'));
      // The GMI formula is defined on mg/dL in every unit.
      expect(text, contains('x average glucose in mg/dL'));
    });
  });
}
