import 'package:meta/meta.dart';
import 'package:steady_core/steady_core.dart';

import 'formats.dart';
import 'templates.dart';

/// A titled piece of analysis text, ready to show.
@immutable
final class InsightText {
  const InsightText(this.title, this.body);

  final String title;
  final String body;

  @override
  bool operator ==(Object other) =>
      other is InsightText && other.title == title && other.body == body;

  @override
  int get hashCode => Object.hash(title, body);

  @override
  String toString() => '$title: $body';
}

/// A label with its formatted value and an optional note under it.
@immutable
final class LabeledValue {
  const LabeledValue(this.label, this.value, {this.note});

  final String label;
  final String value;
  final String? note;

  @override
  bool operator ==(Object other) =>
      other is LabeledValue &&
      other.label == label &&
      other.value == value &&
      other.note == note;

  @override
  int get hashCode => Object.hash(label, value, note);

  @override
  String toString() => '$label: $value${note == null ? '' : ' ($note)'}';
}

/// Turns the typed results of `steady_core` (meal responses, scores,
/// insights, the weekly summary) into the sentences the app shows, from
/// [Templates] and nothing else. Screens receive finished strings.
final class InsightCopy {
  const InsightCopy([this.formats = const Formats()]);

  final Formats formats;

  Formats get _f => formats;
  String get _checkpoint => _f.duration(InsightThresholds.mealCheckpoint);

  /// Shown with every insight and summary.
  String get footer => Templates.footer;

  String verdictLabel(MealVerdict verdict) => switch (verdict) {
    MealVerdict.steady => Templates.verdictSteady,
    MealVerdict.smallBump => Templates.verdictSmallBump,
    MealVerdict.spike => Templates.verdictSpike,
  };

  /// The short label on a meal row: the verdict, or its status when there
  /// is none yet.
  String mealLabel(MealResponse response) => switch (response.status) {
    MealResponseStatus.pending => Templates.mealPendingLabel,
    MealResponseStatus.insufficientData => Templates.mealNoDataLabel,
    MealResponseStatus.complete => verdictLabel(response.verdict!),
  };

  /// What happened after the meal called [title], in one to four
  /// sentences.
  String meal(MealResponse response, {required String title}) {
    final time = _f.time(response.mealTime);
    final windowEnd = _f.time(response.window.end);
    final peak = response.peakMgdl, peakAt = response.peakAt;
    switch (response.status) {
      case MealResponseStatus.insufficientData:
        return fill(Templates.mealNoData, {'time': time});
      case MealResponseStatus.pending:
        return peak == null || peakAt == null
            ? fill(Templates.mealPending, {'time': windowEnd})
            : fill(Templates.mealPendingSoFar, {
                'peak': _f.glucose(peak),
                'peakTime': _f.time(peakAt),
                'time': windowEnd,
              });
      case MealResponseStatus.complete:
        break;
    }
    final name = title.trim().isEmpty ? 'the meal' : title.trim();
    final baseline = _f.glucose(response.baselineMgdl!);
    final rise = _f.change(response.riseMgdl!);
    final window = _f.duration(InsightThresholds.mealWindow);
    final at2h = response.valueAt2hMgdl;
    final back = response.backNearBaselineAt;
    return [
      if (response.verdict == MealVerdict.steady)
        fill(Templates.mealSteady, {
          'title': name,
          'time': time,
          'rise': rise,
          'baseline': baseline,
        })
      else ...[
        fill(Templates.mealRose, {
          'title': name,
          'time': time,
          'rise': rise,
          'baseline': baseline,
          'peak': _f.glucose(peak!),
          'peakTime': _f.time(peakAt!),
        }),
        if (back != null)
          fill(Templates.mealBack, {
            'baseline': baseline,
            'backTime': _f.time(back),
          })
        else
          fill(Templates.mealNotBack, {'baseline': baseline, 'window': window}),
      ],
      if (at2h != null)
        fill(Templates.mealAt2h, {
          'checkpoint': _checkpoint,
          'value': _f.glucose(at2h),
        }),
      if (response.otherMealInWindow)
        fill(Templates.mealShared, {'window': window}),
    ].join(' ');
  }

  /// The prompt for a rise with no meal logged.
  String unloggedRise(RiseEvent rise) => fill(Templates.unloggedRise, {
    'rise': _f.change(rise.riseMgdl),
    'start': _f.time(rise.span.start),
    'peakTime': _f.time(rise.peakAt),
  });

  String get unloggedRiseAction => Templates.unloggedRiseAction;

  String get scoreTitle => Templates.scoreTitle;

  /// Shown instead of a score when the day has too little data.
  String get scoreUnavailable => fill(Templates.scoreNone, {
    'covered': _f.duration(InsightThresholds.scoreMinCovered),
  });

  /// How much of the day the score rests on: "from 13 h of readings".
  /// Whole hours, never under one.
  String scoreBasis(Duration covered) {
    // To the nearest hour, but "24 h" only for a whole day of readings: a
    // short gap must not read as full coverage.
    final most = covered >= const Duration(hours: 24) ? 24 : 23;
    final hours = (covered.inMinutes / 60).round().clamp(1, most);
    return fill(Templates.scoreBasis, {
      'covered': _f.duration(Duration(hours: hours)),
    });
  }

  /// What the day score is, in a few plain sentences, for the sheet that
  /// opens from it.
  InsightText scoreInfo({TargetRange range = TargetRange.standard}) =>
      InsightText(
        Templates.scoreTitle,
        fill(Templates.scoreInfo, {
          'tirWeight': _f.percent(InsightThresholds.scoreTimeInRangeWeight),
          'steadyWeight': _f.percent(InsightThresholds.scoreSteadinessWeight),
          'mealWeight': _f.percent(InsightThresholds.scoreMealsWeight),
          'high': _f.glucose(range.high),
          'checkpoint': _checkpoint,
        }),
      );

  /// The parts of [score], each with its value and its points as a note.
  /// The score is never shown without them.
  List<LabeledValue> scoreParts(
    DailyScore score, {
    TargetRange range = TargetRange.standard,
  }) => [
    for (final part in score.parts)
      LabeledValue(
        switch (part.kind) {
          ScorePartKind.timeInRange => Templates.scoreTimeInRange,
          ScorePartKind.steadiness => Templates.scoreSteadiness,
          ScorePartKind.meals => fill(Templates.scoreMeals, {
            'checkpoint': _checkpoint,
            'high': _f.glucose(range.high),
          }),
        },
        part.kind == ScorePartKind.meals
            ? fill(Templates.scoreMealsValue, {
                'under': '${score.mealsUnderTarget}',
                'counted': '${score.mealsCounted}',
              })
            : _f.percent(part.value),
        note: fill(Templates.scorePoints, {
          'points': '${part.points.round()}',
          'max': '${part.maxPoints.round()}',
        }),
      ),
  ];

  /// The title and sentence for [insight].
  InsightText insight(Insight insight) => switch (insight) {
    WeekOverWeekInsight i => InsightText(
      Templates.weekTitle,
      fill(Templates.weekBody, {
        'thisTir': _f.percent(i.thisWeek.timeInRanges.inRange),
        'lastTir': _f.percent(i.lastWeek.timeInRanges.inRange),
        'thisMean': _f.glucose(i.thisWeek.meanMgdl!),
        'lastMean': _f.glucose(i.lastWeek.meanMgdl!),
      }),
    ),
    DayPartInsight i => InsightText(
      Templates.dayPartTitle,
      [
        fill(Templates.dayPartBody, {
          'days': '${i.period.duration.inHours ~/ 24}',
          'from': _f.hourMinute(i.startHour),
          'to': _f.hourMinute(i.endHour),
          'share': _f.percent(i.timeInRange),
          'overall': _f.percent(i.overallTimeInRange),
        }),
        if (i.aboveRange >= 0.005)
          fill(Templates.dayPartAbove, {'above': _f.percent(i.aboveRange)}),
        if (i.belowRange >= 0.005)
          fill(Templates.dayPartBelow, {'below': _f.percent(i.belowRange)}),
      ].join(' '),
    ),
    SameMealInsight i => InsightText(
      fill(Templates.sameMealTitle, {'title': i.title, 'count': '${i.count}'}),
      fill(Templates.sameMealBody, {
        'title': i.title,
        'span': _f.span(i.minRiseMgdl, i.maxRiseMgdl),
        'mean': _f.change(i.meanRiseMgdl),
        'peak': _f.glucose(i.meanPeakMgdl),
      }),
    ),
    ActivityAfterMealInsight i => InsightText(
      Templates.activityTitle,
      fill(Templates.activityBody, {
        'activeCount': _f.count(i.activeCount, 'meal', 'meals'),
        'within': _f.duration(InsightThresholds.activityAfterMeal),
        'activeRise': _f.change(i.activeMeanRiseMgdl),
        'restCount': _f.count(i.restCount, 'meal', 'meals'),
        'restRise': _f.change(i.restMeanRiseMgdl),
      }),
    ),
  };

  /// The label for figures that do not yet cover two weeks of data.
  String get earlyEstimate => fill(Templates.earlyEstimate, {
    'days': '${MetricThresholds.sufficientPeriod.inDays}',
    'coverage': _f.percent(MetricThresholds.sufficientCoverage),
  });

  /// The methodology page: every formula and threshold, with the numbers
  /// read from `MetricThresholds`, `InsightThresholds` and [range].
  List<InsightText> methodology({TargetRange range = TargetRange.standard}) {
    final low = _f.glucose(range.low), high = _f.glucose(range.high);
    final coverage = _f.percent(InsightThresholds.sampleMinCoverage);
    return [
      InsightText(
        Templates.methodBandsTitle,
        fill(Templates.methodBands, {
          'cap': _f.duration(MetricThresholds.maxSampleWeight),
          'low': low,
          'high': high,
          'veryLow': _f.glucose(range.veryLow),
          'veryHigh': _f.glucose(range.veryHigh),
        }),
      ),
      InsightText(
        Templates.methodAverageTitle,
        fill(Templates.methodAverage, {
          'intercept': '${MetricThresholds.gmiIntercept}',
          'slope': '${MetricThresholds.gmiSlope}',
          'days': '${MetricThresholds.sufficientPeriod.inDays}',
          'coverage': _f.percent(MetricThresholds.sufficientCoverage),
        }),
      ),
      InsightText(
        Templates.methodEventsTitle,
        fill(Templates.methodEvents, {
          'rise': _f.change(MetricThresholds.riseMinMgdl),
          'lookback': _f.duration(MetricThresholds.riseLookback),
          'low': low,
          'lowMin': _f.duration(MetricThresholds.lowMinDuration),
          'nightStart': _f.hourMinute(MetricThresholds.nightStartHour),
          'nightEnd': _f.hourMinute(MetricThresholds.nightEndHour),
          'mealLookback': _f.duration(InsightThresholds.unloggedMealLookback),
        }),
      ),
      InsightText(
        Templates.methodMealsTitle,
        fill(Templates.methodMeals, {
          'lookback': _f.duration(InsightThresholds.mealBaselineLookback),
          'window': _f.duration(InsightThresholds.mealWindow),
          'coverage': _f.percent(InsightThresholds.mealMinCoverage),
          'near': _f.change(InsightThresholds.mealNearBaselineMgdl),
          'steady': _f.change(InsightThresholds.steadyBelowMgdl),
          'spike': _f.change(InsightThresholds.spikeAboveMgdl),
          'high': high,
        }),
      ),
      InsightText(
        Templates.methodScoreTitle,
        fill(Templates.methodScore, {
          'tirWeight': _f.percent(InsightThresholds.scoreTimeInRangeWeight),
          'steadyWeight': _f.percent(InsightThresholds.scoreSteadinessWeight),
          'mealWeight': _f.percent(InsightThresholds.scoreMealsWeight),
          'cvCeiling': _f.percent(InsightThresholds.scoreCvCeiling / 100),
          'high': high,
          'checkpoint': _checkpoint,
          'covered': _f.duration(InsightThresholds.scoreMinCovered),
        }),
      ),
      InsightText(
        Templates.methodPatternsTitle,
        fill(Templates.methodPatterns, {
          'min': '${InsightThresholds.minSamples}',
          'coverage': coverage,
          'week': '${InsightThresholds.weekDays}',
          'partHours': '${InsightThresholds.dayPartHours}',
          'gap': '${(InsightThresholds.dayPartMinGap * 100).round()}',
          'within': _f.duration(InsightThresholds.activityAfterMeal),
          'activityMin': _f.duration(InsightThresholds.activityMinDuration),
          'steps': '${InsightThresholds.activityMinSteps}',
        }),
      ),
    ];
  }
}
