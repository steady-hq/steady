import 'package:steady_core/steady_core.dart';

/// The situations a read can suit, as written in `content/snacks.json`
/// (`triggers`), and the rules that say which of them the data shows.
///
/// A read is offered where its trigger fires, so the person meets it when
/// it is about what they are looking at. The rules only describe the data;
/// they never judge it.
abstract final class ReadTrigger {
  static const afterMealSpike = 'after_meal_spike';
  static const postWalk = 'post_walk';
  static const overnightHigh = 'overnight_high';
  static const overnightLow = 'overnight_low';
  static const highVariability = 'high_variability';
  static const highTimeInRange = 'high_time_in_range';
  static const lowReading = 'low_reading';
  static const weeklySummary = 'weekly_summary';
  static const noData = 'no_data';
  static const firstWeek = 'first_week';

  /// Every trigger, for checks against the content.
  static const all = [
    lowReading,
    overnightLow,
    afterMealSpike,
    postWalk,
    overnightHigh,
    highVariability,
    highTimeInRange,
    weeklySummary,
    firstWeek,
    noData,
  ];

  /// How long the sensor's first stretch counts as "new to this".
  static const firstWeekSpan = Duration(days: 7);

  /// A day needs this much data before it says anything about steadiness
  /// or time in range.
  static const minDay = Duration(hours: 6);

  /// Time above range in a night that makes it "a high night".
  static const nightAbove = Duration(hours: 1);

  /// Coefficient of variation (percent) at or above which glucose counts
  /// as variable; the consensus target is below 36.
  static const variableCv = 36.0;

  /// Time in range at or above which a day counts as mostly in range.
  static const mostlyInRange = 0.9;

  /// The same for a period of days, where the consensus target is 70%.
  static const periodInRange = 0.7;

  /// Why a read is shown, in a few words, when the moment says it better
  /// than the read's topic does; null otherwise. A trigger that comes from
  /// the numbers gets no label of its own: one read can suit several, and
  /// "About time in range" over a read on sick days would be wrong.
  static String? reason(String? trigger) => switch (trigger) {
    weeklySummary => 'About your summary',
    firstWeek => 'For your first days',
    noData => 'While you wait for readings',
    _ => null,
  };

  /// What today shows, most pressing first.
  static List<String> forDay({
    required DaySummary day,
    required Iterable<LogEntry> entries,
    required DateTime now,
    required DateTime? earliest,
    GlucoseBand? current,
  }) {
    final stats = day.stats;
    final night = day.night;
    final enough = stats.hasData && _covered(stats) >= minDay;
    final nightAboveRange =
        (night.stats.timeInBands[GlucoseBand.high] ?? Duration.zero) +
        (night.stats.timeInBands[GlucoseBand.veryHigh] ?? Duration.zero);
    final cv = stats.cvPercent;
    final walked = entries.any(
      (e) => e is ActivityEntry && day.day.contains(e.time),
    );
    return [
      if (current == GlucoseBand.low ||
          current == GlucoseBand.veryLow ||
          day.lows.isNotEmpty)
        lowReading,
      if (night.lows.isNotEmpty) overnightLow,
      // Before what an ordinary day shows: the basics come first.
      if (earliest == null || now.difference(earliest) < firstWeekSpan)
        firstWeek,
      if (day.rises.isNotEmpty) afterMealSpike,
      if (walked) postWalk,
      if (nightAboveRange >= nightAbove) overnightHigh,
      if (enough && cv != null && cv >= variableCv) highVariability,
      if (enough && stats.timeInRanges.inRange >= mostlyInRange)
        highTimeInRange,
    ];
  }

  /// What a period of days shows.
  static List<String> forPeriod(GlucoseStats stats) {
    if (!stats.hasData) return const [noData];
    final cv = stats.cvPercent;
    return [
      if (stats.timeBelowRange > Duration.zero) lowReading,
      if (cv != null && cv >= variableCv) highVariability,
      if (stats.timeInRanges.inRange >= periodInRange) highTimeInRange,
      // Insights is the summary of a period, and shares it as a report.
      weeklySummary,
    ];
  }

  static Duration _covered(GlucoseStats stats) =>
      stats.timeInBands.values.fold(Duration.zero, (a, b) => a + b);
}
