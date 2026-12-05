import 'package:steady_core/steady_core.dart';

/// Typed results with round numbers, shared by the copy tests. Times are
/// local so the expected strings hold in any time zone.
DateTime t(int hour, [int minute = 0, int day = 15]) =>
    DateTime(2026, 1, day, hour, minute);

final spikeMeal = MealResponse(
  mealId: 'm',
  mealTime: t(12, 30),
  status: MealResponseStatus.complete,
  baselineMgdl: 110,
  peakMgdl: 172,
  peakAt: t(13, 15),
  valueAt2hMgdl: 121,
  backNearBaselineAt: t(14, 40),
  verdict: MealVerdict.spike,
);

final bumpMeal = MealResponse(
  mealId: 'm',
  mealTime: t(12, 30),
  status: MealResponseStatus.complete,
  baselineMgdl: 100,
  peakMgdl: 145,
  peakAt: t(13, 30),
  verdict: MealVerdict.smallBump,
  otherMealInWindow: true,
);

final steadyMeal = MealResponse(
  mealId: 'm',
  mealTime: t(12, 30),
  status: MealResponseStatus.complete,
  baselineMgdl: 104,
  peakMgdl: 116,
  peakAt: t(13),
  valueAt2hMgdl: 106,
  verdict: MealVerdict.steady,
);

final pendingMeal = MealResponse(
  mealId: 'm',
  mealTime: t(12, 30),
  status: MealResponseStatus.pending,
  baselineMgdl: 110,
  peakMgdl: 150,
  peakAt: t(13),
);

final justLoggedMeal = MealResponse(
  mealId: 'm',
  mealTime: t(12, 30),
  status: MealResponseStatus.pending,
  baselineMgdl: 110,
);

final noDataMeal = MealResponse(
  mealId: 'm',
  mealTime: t(12, 30),
  status: MealResponseStatus.insufficientData,
);

final sampleRise = RiseEvent(
  span: TimeRange(t(10), t(11, 30)),
  baselineMgdl: 102,
  peakMgdl: 150,
  peakAt: t(10, 40),
  isOngoing: false,
);

const scoreWithMeals = DailyScore(
  timeInRange: ScorePart(ScorePartKind.timeInRange, 0.8, 0.60),
  steadiness: ScorePart(ScorePartKind.steadiness, 0.6, 0.25),
  meals: ScorePart(ScorePartKind.meals, 2 / 3, 0.15),
  mealsCounted: 3,
  mealsUnderTarget: 2,
);

const scoreNoMeals = DailyScore(
  timeInRange: ScorePart(ScorePartKind.timeInRange, 0.8, 0.60 / 0.85),
  steadiness: ScorePart(ScorePartKind.steadiness, 0.6, 0.25 / 0.85),
  meals: null,
  mealsCounted: 0,
  mealsUnderTarget: 0,
);

GlucoseReading _r(DateTime time, double mgdl) =>
    GlucoseReading(time: time, mgdl: mgdl, source: SourceId.demo);

/// Readings every 5 minutes over January days [from] to [to] (exclusive),
/// with values by day and minute of the day.
List<GlucoseReading> days(
  int from,
  int to,
  double Function(int day, int minute) value,
) => [
  for (var d = from; d < to; d++)
    for (var m = 0; m < 1440; m += 5) _r(t(0, m, d), value(d, m)),
];

/// 100, with a 40-point bump after an 8:00 breakfast.
double _bump(int m) {
  final x = m - 480;
  if (x <= 0 || x >= 120) return 100;
  return x <= 45 ? 100 + 40 * x / 45 : 140 - 40 * (x - 45) / 75;
}

/// Jan 1 to 7: 200 from 18:00, else 100. Jan 8 to 14: 100 with a
/// breakfast bump, breakfast logged each day.
final twoWeeks = GlucoseSeries.resolve(
  days(1, 15, (d, m) => d < 8 ? (m >= 1080 ? 200 : 100) : _bump(m)),
);

final breakfasts = [
  for (var d = 8; d < 15; d++)
    MealEntry(
      id: 'b$d',
      time: t(8, 0, d),
      utcOffset: Duration.zero,
      title: 'Oatmeal',
    ),
];

final weekInsight = WeekOverWeekInsight(
  period: TimeRange(t(0, 0, 1), t(0, 0, 15)),
  priority: 80,
  thisWeek: GlucoseStats.of(
    GlucoseSeries.resolve(days(8, 15, (_, _) => 100)),
    TimeRange(t(0, 0, 8), t(0, 0, 15)),
  ),
  lastWeek: GlucoseStats.of(
    GlucoseSeries.resolve(days(1, 8, (_, m) => m < 720 ? 200 : 100)),
    TimeRange(t(0, 0, 1), t(0, 0, 8)),
  ),
  thisWeekDays: 7,
  lastWeekDays: 7,
);

final dayPartInsight = DayPartInsight(
  period: TimeRange(t(0, 0, 1), t(0, 0, 15)),
  priority: 60,
  startHour: 18,
  endHour: 24,
  timeInRange: 0.55,
  aboveRange: 0.45,
  belowRange: 0,
  overallTimeInRange: 0.78,
  days: 14,
);

final nightPartInsight = DayPartInsight(
  period: TimeRange(t(0, 0, 1), t(0, 0, 15)),
  priority: 60,
  startHour: 0,
  endHour: 6,
  timeInRange: 0.5,
  aboveRange: 0,
  belowRange: 0.5,
  overallTimeInRange: 0.875,
  days: 14,
);

final sameMealInsight = SameMealInsight(
  period: TimeRange(t(0, 0, 1), t(0, 0, 15)),
  priority: 44,
  title: 'Oatmeal',
  count: 4,
  meanRiseMgdl: 41,
  minRiseMgdl: 22,
  maxRiseMgdl: 58,
  meanPeakMgdl: 149,
);

final activityInsight = ActivityAfterMealInsight(
  period: TimeRange(t(0, 0, 1), t(0, 0, 15)),
  priority: 65,
  activeCount: 5,
  activeMeanRiseMgdl: 38,
  restCount: 9,
  restMeanRiseMgdl: 55,
);
