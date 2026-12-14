/// Every sentence of analysis the app can say, as templates with
/// `{placeholders}`. This is the only place such text is written.
///
/// Rules: describe what the data did, with the
/// number and the time. No instructions, no judgements, no conditions, no
/// advice. `test/copy/wording_test.dart` scans [all] and fails the build
/// on a word from `forbiddenWording`.
abstract final class Templates {
  // Meal views.
  static const verdictSteady = 'Steady';
  static const verdictSmallBump = 'Small bump';
  static const verdictSpike = 'Spike';
  static const mealPendingLabel = 'In progress';
  static const mealNoDataLabel = 'Not enough data';
  static const mealPending =
      'Readings for this meal are still coming in. The view completes at '
      '{time}.';
  static const mealPendingSoFar =
      'Highest so far: {peak} at {peakTime}. The view completes at {time}.';
  static const mealNoData =
      'There were not enough sensor readings around {time} to describe this '
      'meal.';
  static const mealSteady =
      'After {title} at {time} glucose stayed within {rise} of {baseline}.';
  static const mealRose =
      'After {title} at {time} you rose {rise}, from {baseline} to {peak} at '
      '{peakTime}.';
  static const mealBack = 'You were back near {baseline} by {backTime}.';
  static const mealNotBack =
      'Glucose was not back near {baseline} within {window}.';
  static const mealAt2h = '{checkpoint} after the meal: {value}.';
  static const mealShared =
      'Another meal was logged within {window}, so this curve reflects both.';

  // Unlogged rise prompt.
  static const unloggedRise =
      'Glucose rose {rise} between {start} and {peakTime}. Was there a meal?';
  static const unloggedRiseAction = 'Tag a meal';

  // Day score.
  static const scoreTitle = 'Day score';
  static const scoreTimeInRange = 'Time in range';
  static const scoreSteadiness = 'Steadiness';
  // Short enough for one line under the score; the info sheet says when
  // a meal is checked.
  static const scoreMeals = 'Meals';
  static const scoreMealsValue = '{under} of {counted} at or under {high}';
  static const scorePoints = '{points} of {max}';
  static const scoreInfo =
      'The day score runs from 0 to 100. It adds up three things about the '
      'day: time in range ({tirWeight} of the score), steadiness, which is '
      'how little glucose moved around ({steadyWeight}), and the share of '
      'logged meals at or under {high} {checkpoint} later ({mealWeight}). '
      'On a day without logged meals the first two make up the whole '
      'score. It counts only the hours that have sensor readings; hours '
      'without readings are left out. It is a summary of these numbers and '
      'nothing else.';
  static const scoreBasis = 'from {covered} of readings';
  static const scoreNone =
      'A day score appears once there are {covered} of sensor readings.';

  // Patterns.
  static const weekTitle = 'Last 7 days and the 7 before';
  static const weekBody =
      'Time in range was {thisTir} over the last 7 days and {lastTir} over '
      'the 7 days before. Average glucose was {thisMean} and {lastMean}.';
  static const dayPartTitle = 'Time of day';
  static const dayPartBody =
      'Over the last {days} days, time in range was lowest between {from} '
      'and {to}: {share}, against {overall} across the whole day.';
  static const dayPartAbove = 'Above range in those hours: {above}.';
  static const dayPartBelow = 'Below range in those hours: {below}.';
  static const sameMealTitle = '{title}, {count} times';
  static const sameMealBody =
      'The rise after {title} ranged from {span} and was {mean} on average. '
      'The average peak was {peak}.';
  static const activityTitle = 'Meals and activity';
  static const activityBody =
      'After the {activeCount} followed by activity within {within}, the '
      'average rise was {activeRise}. After the {restCount} without, it was '
      '{restRise}.';

  // Notes shared by Insights and the report.
  static const earlyEstimate =
      'Early estimate: based on less than {days} days with sensor data for '
      '{coverage} of the time.';

  // Insights screen.
  static const insightsPeriod = 'Period';
  static const insightsRange = 'in range {low} to {high}';
  static const insightsTirSemantics = '{share} in range, {low} to {high}';
  static const legendVeryLow = 'Very low {share}';
  static const legendLow = 'Low {share}';
  static const legendHigh = 'High {share}';
  static const legendVeryHigh = 'Very high {share}';
  static const tileAverage = 'Average';
  static const tileGmi = 'GMI';
  static const tileVariability = 'Variability';
  static const tileWear = 'Sensor data';
  static const tileHint = 'What is this?';
  static const sectionTypicalDay = 'Your typical day';
  static const typicalDaySemantics =
      'Typical day, {dates}: median glucose with the '
      'middle 50 and 90 percent of readings, against the range {low} to '
      '{high}.';
  static const typicalDayNone =
      'The typical day appears once there are readings across the day.';
  static const sectionOvernight = 'Overnight';
  static const overnightBody =
      'From {from} to {to}, over {nights}: time in range {tir}, average '
      'glucose {mean}.';
  static const overnightLows =
      'Nights with time below {low} for {minutes} min or longer: {count}.';
  static const sleepBody =
      'Sleep data for {nights}, {asleep} asleep on average. While asleep: '
      'time in range {tir}, average glucose {mean}.';
  static const overnightNone =
      'Overnight figures appear once there are nights with sensor data.';
  static const sectionPatterns = 'Patterns';
  static const patternsNone =
      'No patterns yet. They appear when there are enough days or meals to '
      'compare.';
  static const insightsBasis = 'Based on sensor data from {dates}.';
  static const insightsNoData = 'No sensor readings from {dates}.';

  // Insights pages: which period, and how it compares with the one before.
  static const insightsThisWeek = 'This week';
  static const insightsLastWeek = 'Last week';
  static const insightsWeekOf = 'Week of {date}';
  static const insightsLast90 = 'Last 90 days';
  static const insightsNinetyTo = '90 days to {date}';
  static const insightsDates = '{start} to {end}';
  static const insightsDatesSoFar = '{start} to today';
  static const insightsEarlier = 'Previous {period}';
  static const insightsLater = 'Next {period}';
  static const compareUp = 'Up {points} from {previous} ({value})';
  static const compareDown = 'Down {points} from {previous} ({value})';
  static const compareSame = 'Same as {previous} ({value})';
  static const prevLastWeek = 'last week';
  static const prevWeekBefore = 'the week before';
  static const prevLastMonth = 'last month';
  static const prevMonthBefore = 'the month before';
  static const prevNinetyBefore = 'the 90 days before';
  static const tilePrevious = 'was {value}';
  static const sectionWeeks = 'Week by week';
  static const weeksHint = 'Tap a week to open it.';
  static const weekBarSemantics = 'Week of {date}: {value}';
  static const noValue = 'no readings';
  static const insightsEmpty = 'No readings';

  // Sharing the report from Insights.
  static const shareAction = 'Share';
  static const shareCancel = 'Cancel';
  static const sharePeriod = 'Period';
  static const shareFortnight = 'Last 14 days';
  static const shareFortnightNote = 'The period most glucose reports use';
  static const shareOnScreenNote = 'What Insights shows now, {dates}';
  static const shareContents =
      'Time in ranges, numbers compared with the period before, the '
      'typical day and each day.';
  static const shareName = 'Name on the report';
  static const shareNameNote = 'Set in Settings and kept on this phone.';
  static const shareNameNone = 'None';
  static const sharePdf = 'Share PDF';

  // "What is this?" sheets for the Insights numbers.
  static const infoDone = 'Done';
  static const infoTirTitle = 'Time in range';
  static const infoTir =
      'The share of time with sensor readings from {low} to {high}. The bar '
      'also shows time below {low}, with under {veryLow} as very low, and '
      'time above {high}, with over {veryHigh} as very high. Each reading '
      'stands for the time until the next one, up to {cap}.';
  static const infoAverageTitle = 'Average glucose';
  static const infoAverage =
      'The average of your sensor readings over the period, weighted by '
      'the time each reading stands for.';
  static const infoGmiTitle = 'GMI, glucose management indicator';
  static const infoGmi =
      'A percentage worked out from your average sensor glucose over the '
      'period. It is an estimate from sensor data, not a lab test, and a lab '
      'result can differ from it. The formula: {intercept} + {slope} x '
      'average glucose in mg/dL (Bergenstal et al. 2018).';
  static const infoVariabilityTitle = 'Variability (CV)';
  static const infoVariability =
      'How much your readings moved up and down around their average: the '
      'bigger the swings, the higher the number. It is the coefficient of '
      'variation (CV), the standard deviation of the readings divided by '
      'their average, as a percentage.';
  static const infoWearTitle = 'Sensor data';
  static const infoWear =
      'The share of the period with sensor data. A gap of more than {cap} '
      'between readings counts as no data.';

  // Glucose report: the shareable PDF and its name setting.
  static const reportLink = 'Share report';
  static const reportTitle = 'Glucose report';
  static const reportFileTitle = 'Steady glucose report';
  static const reportsHeader = 'Reports';
  static const reportNameSetting = 'Name';
  static const reportNameHint = 'Optional';
  static const reportNameNote =
      'Printed at the top of each report you share. Kept only on this phone.';
  static const reportShareFailed = 'The PDF could not be shared.';
  static const reportNoData = 'No sensor data in this period yet.';
  static const reportPeriod = '{days} days: {dates}';
  static const reportDates = '{start} to {end}';
  static const reportCreated = 'Created {date}';
  static const reportRange = 'range {span}';
  static const reportPage = 'Page {page} of {pages}';
  static const reportFooter =
      'Made with Steady, for people who wear a CGM. Not a medical device. It '
      'is not medical advice.';
  static const reportTirTitle = 'Time in ranges';
  static const reportTirSub = 'Share of sensor time in each band.';
  static const reportVeryHigh = 'Very high';
  static const reportHigh = 'High';
  static const reportInRange = 'In range';
  static const reportLow = 'Low';
  static const reportVeryLow = 'Very low';
  static const reportAbove = 'Above {value}';
  static const reportBelow = 'Below {value}';
  static const reportBetween = '{from} to {to}';
  static const reportPerDay = '{time} a day';
  static const reportStatsTitle = 'Statistics';
  static const reportStatsSub = 'Next to the {days} days before, {dates}.';
  static const reportStatsNoBefore = 'No readings from the {days} days before.';
  static const reportThisPeriod = 'This period';
  static const reportBefore = 'Before';
  static const reportAverage = 'Average glucose';
  static const reportGmi = 'GMI';
  static const reportGmiNote = 'Estimated from the average';
  static const reportCv = 'Variability (CV)';
  static const reportCvNote = 'SD as a share of the average';
  static const reportSd = 'Standard deviation';
  static const reportSensor = 'Sensor active';
  static const reportSensorNote = 'Share of the period with readings';
  static const reportTir = 'Time in range';
  static const reportEarly =
      'Less than {days} days of sensor data, or under {coverage} of the time '
      'covered: figures are an early estimate.';
  static const reportPatternTitle = 'Daily pattern';
  static const reportPatternSub = 'All {days} days laid over one 24-hour day.';
  static const reportLegendOuter = '5th to 95th percentile';
  static const reportLegendInner = '25th to 75th percentile';
  static const reportLegendMedian = 'Median';
  static const reportPartsTitle = 'Time of day';
  static const reportNight = 'Night';
  static const reportMorning = 'Morning';
  static const reportAfternoon = 'Afternoon';
  static const reportEvening = 'Evening';
  static const reportMedian = 'Median';
  static const reportBelowRange = 'Below range';
  static const reportAboveRange = 'Above range';
  static const reportDaysTitle = 'Every day';
  static const reportLastDaysTitle = 'The last {days} days';
  static const reportDaysSub =
      'Midnight to midnight on one scale. Marks underneath: logged meals '
      '(triangles) and activity (bars). Under each day: time in range and '
      'average.';
  static const reportDayAverage = 'avg {value}';
  static const reportStretchTitle = 'Highs and lows';
  static const reportStretchSub =
      'Every stretch below {low} or above {veryHigh} lasting {min} or more.';
  static const reportStretchNone = 'None in this period.';
  static const reportStretchMore = '{count} earlier ones are not listed.';
  static const reportDate = 'Date';
  static const reportBand = 'Band';
  static const reportStart = 'Start';
  static const reportLength = 'Length';
  static const reportExtreme = 'Lowest or highest';
  static const reportTableTitle = 'Day by day';
  static const reportTableSub =
      'Glucose in {unit}. Bands as a share of each day\'s sensor time.';
  static const reportSensorCol = 'Sensor';
  static const reportAverageCol = 'Average';
  static const reportLowest = 'Lowest';
  static const reportHighest = 'Highest';
  static const reportMeals = 'Meals';
  static const reportTotal = '{days} days';
  static const reportMethodTitle = 'How these numbers are worked out';
  static const reportMethodBandsTitle = 'Time in ranges';
  static const reportMethodBands =
      'Each reading stands for the time until the next one, up to {cap}; '
      'longer stretches count as no data. Very low is under {veryLow}, low '
      'under {low}, in range from {low} to {high}, high over {high} and very '
      'high over {veryHigh}. These are the limits set in the app; the '
      'standard ones come from the international consensus on CGM time in '
      'range (Battelino et al. 2019).';
  static const reportMethodPatternTitle = 'Daily pattern';
  static const reportMethodPattern =
      'Readings grouped into {bin} slots of the day across all days; the '
      '5th, 25th, 50th, 75th and 95th percentile of each slot, lightly '
      'smoothed. The time of day table uses {hours}-hour parts from '
      'midnight.';
  static const reportMethodStretchTitle = 'Highs and lows';
  static const reportMethodStretch =
      'A stretch counts when readings stay below {low} or above {veryHigh} '
      'for at least {min} without a break in the data.';
  static const reportMethodSourceTitle = 'Source';
  static const reportMethodSource =
      'Readings as the sensor\'s own app shared them, stored on this phone. '
      'Steady does not change or correct sensor values.';

  // Footer shown with every insight and summary.
  static const footer =
      'Steady describes your sensor data. It is not medical advice. Talk '
      'with your care team about decisions.';

  // Methodology page. Numbers are filled in from the thresholds in
  // steady_core, so this text cannot drift from the code.
  static const methodBandsTitle = 'Time in range';
  static const methodBands =
      'Each reading stands for the time until the next one, up to {cap}. '
      'Longer stretches count as no data. Time in range is the share of that '
      'time from {low} to {high}. Below range is under {low}, with under '
      '{veryLow} shown separately. Above range is over {high}, with over '
      '{veryHigh} shown separately. The limits follow the international '
      'consensus on CGM metrics (Battelino et al. 2019). All '
      'four limits can be changed in Settings, by preset or one by one.';
  static const methodAverageTitle = 'Average, GMI and variability';
  static const methodAverage =
      'Average glucose is weighted by time. GMI (%) = {intercept} + {slope} '
      'x average glucose in mg/dL (Bergenstal et al. 2018). '
      'It is an estimate from sensor data, not a lab test. Variability (CV) '
      'is the standard deviation divided by the average. A figure is '
      'labelled an early estimate until it covers {days} days with sensor '
      'data for {coverage} of the time.';
  static const methodEventsTitle = 'Rises, lows and nights';
  static const methodEvents =
      'A rise is an increase of at least {rise} over the lowest reading of '
      'the {lookback} before. A low is time under {low} lasting {lowMin} or '
      'longer. The night runs from {nightStart} to {nightEnd}. A rise with '
      'no meal logged from {mealLookback} before it started up to its peak '
      'gets a prompt to tag one; rises that start during the night do not.';
  static const methodMealsTitle = 'Meal views';
  static const methodMeals =
      'The starting level is the median of the readings in the {lookback} '
      'before the meal. The view covers the {window} after it and needs '
      'sensor data for {coverage} of that time. The rise is the highest '
      'reading minus the starting level. "Back near" means within {near} of '
      'the starting level, after the peak. Steady: a rise under {steady}. '
      'Spike: a rise over {spike}, or a rise of {steady} or more that peaks '
      'above {high}. Small bump: everything between.';
  static const methodScoreTitle = 'Day score';
  static const methodScore =
      'The day score runs from 0 to 100 and is the sum of three parts: time '
      'in range ({tirWeight} of the score), steadiness ({steadyWeight}), '
      'which is 1 minus CV divided by {cvCeiling}, kept between 0 and 1, '
      'and the share of logged meals at or under {high} {checkpoint} later '
      '({mealWeight}). On a day without logged meals the first two parts '
      'make up the whole score in the same proportion. The score is a '
      'summary of these three numbers and nothing else; a day needs '
      '{covered} of sensor readings to get one.';
  static const methodPatternsTitle = 'Patterns';
  static const methodPatterns =
      'Patterns compare groups of your own days or meals and are shown only '
      'when each group has at least {min} entries. A day counts when it has '
      'sensor data for {coverage} of it. Weeks are compared over {week} days '
      'each. Time of day uses {partHours}-hour parts from midnight and is '
      'shown when one part is at least {gap} points under the whole day. '
      'Meals are matched by title. A meal counts as followed by activity '
      'when, within {within} of it, there was a logged activity or workout '
      'of {activityMin} or longer, or {steps} steps. Patterns describe what '
      'happened; they do not show what caused it.';

  /// Every template above, for the wording scan.
  static const all = <String>[
    reportLink,
    reportTitle,
    reportFileTitle,
    reportsHeader,
    reportNameSetting,
    reportNameHint,
    reportNameNote,
    reportShareFailed,
    reportNoData,
    reportPeriod,
    reportDates,
    reportCreated,
    reportRange,
    reportPage,
    reportFooter,
    reportTirTitle,
    reportTirSub,
    reportVeryHigh,
    reportHigh,
    reportInRange,
    reportLow,
    reportVeryLow,
    reportAbove,
    reportBelow,
    reportBetween,
    reportPerDay,
    reportStatsTitle,
    reportStatsSub,
    reportStatsNoBefore,
    reportThisPeriod,
    reportBefore,
    reportAverage,
    reportGmi,
    reportGmiNote,
    reportCv,
    reportCvNote,
    reportSd,
    reportSensor,
    reportSensorNote,
    reportTir,
    reportEarly,
    reportPatternTitle,
    reportPatternSub,
    reportLegendOuter,
    reportLegendInner,
    reportLegendMedian,
    reportPartsTitle,
    reportNight,
    reportMorning,
    reportAfternoon,
    reportEvening,
    reportMedian,
    reportBelowRange,
    reportAboveRange,
    reportDaysTitle,
    reportLastDaysTitle,
    reportDaysSub,
    reportDayAverage,
    reportStretchTitle,
    reportStretchSub,
    reportStretchNone,
    reportStretchMore,
    reportDate,
    reportBand,
    reportStart,
    reportLength,
    reportExtreme,
    reportTableTitle,
    reportTableSub,
    reportSensorCol,
    reportAverageCol,
    reportLowest,
    reportHighest,
    reportMeals,
    reportTotal,
    reportMethodTitle,
    reportMethodBandsTitle,
    reportMethodBands,
    reportMethodPatternTitle,
    reportMethodPattern,
    reportMethodStretchTitle,
    reportMethodStretch,
    reportMethodSourceTitle,
    reportMethodSource,
    verdictSteady,
    verdictSmallBump,
    verdictSpike,
    mealPendingLabel,
    mealNoDataLabel,
    mealPending,
    mealPendingSoFar,
    mealNoData,
    mealSteady,
    mealRose,
    mealBack,
    mealNotBack,
    mealAt2h,
    mealShared,
    unloggedRise,
    unloggedRiseAction,
    scoreTitle,
    scoreTimeInRange,
    scoreSteadiness,
    scoreMeals,
    scoreMealsValue,
    scorePoints,
    scoreInfo,
    scoreBasis,
    scoreNone,
    weekTitle,
    weekBody,
    dayPartTitle,
    dayPartBody,
    dayPartAbove,
    dayPartBelow,
    sameMealTitle,
    sameMealBody,
    activityTitle,
    activityBody,
    earlyEstimate,
    footer,
    methodBandsTitle,
    methodBands,
    methodAverageTitle,
    methodAverage,
    methodEventsTitle,
    methodEvents,
    methodMealsTitle,
    methodMeals,
    methodScoreTitle,
    methodScore,
    methodPatternsTitle,
    methodPatterns,
    insightsPeriod,
    insightsRange,
    insightsTirSemantics,
    legendVeryLow,
    legendLow,
    legendHigh,
    legendVeryHigh,
    tileAverage,
    tileGmi,
    tileVariability,
    tileWear,
    tileHint,
    sectionTypicalDay,
    typicalDaySemantics,
    typicalDayNone,
    sectionOvernight,
    overnightBody,
    overnightLows,
    sleepBody,
    overnightNone,
    sectionPatterns,
    patternsNone,
    insightsBasis,
    insightsNoData,
    insightsThisWeek,
    insightsLastWeek,
    insightsWeekOf,
    insightsLast90,
    insightsNinetyTo,
    insightsDates,
    insightsDatesSoFar,
    insightsEarlier,
    insightsLater,
    compareUp,
    compareDown,
    compareSame,
    prevLastWeek,
    prevWeekBefore,
    prevLastMonth,
    prevMonthBefore,
    prevNinetyBefore,
    tilePrevious,
    sectionWeeks,
    weeksHint,
    weekBarSemantics,
    noValue,
    insightsEmpty,
    shareAction,
    shareCancel,
    sharePeriod,
    shareFortnight,
    shareFortnightNote,
    shareOnScreenNote,
    shareContents,
    shareName,
    shareNameNote,
    shareNameNone,
    sharePdf,
    infoDone,
    infoTirTitle,
    infoTir,
    infoAverageTitle,
    infoAverage,
    infoGmiTitle,
    infoGmi,
    infoVariabilityTitle,
    infoVariability,
    infoWearTitle,
    infoWear,
  ];
}

final _placeholder = RegExp(r'\{(\w+)\}');

/// Fills the `{placeholders}` of [template] from [values]. Throws when a
/// placeholder has no value or a value has no placeholder, so a template
/// and its caller cannot drift apart unnoticed.
String fill(String template, [Map<String, String> values = const {}]) {
  final used = <String>{};
  final out = template.replaceAllMapped(_placeholder, (m) {
    final key = m[1]!;
    final value = values[key];
    if (value == null) {
      throw ArgumentError('No value for {$key} in "$template"');
    }
    used.add(key);
    return value;
  });
  final unused = values.keys.where((k) => !used.contains(k));
  if (unused.isNotEmpty) {
    throw ArgumentError('Unused values $unused for "$template"');
  }
  return out;
}
