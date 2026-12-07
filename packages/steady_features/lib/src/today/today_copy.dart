import 'package:steady_core/steady_core.dart';

import '../copy/shell_copy.dart';

/// Wording on the Today screen. It describes what the readings show, in
/// calm words, and never suggests what to eat, take or do.
abstract final class TodayCopy {
  static const title = 'Home';
  static const todayLabel = 'Today';
  static const earlierDay = 'Earlier day';
  static const laterDay = 'Later day';
  static const earlierWeek = 'Earlier week';
  static const laterWeek = 'Later week';
  static const lastWeekLabel = 'Last 7 days';
  static const weekListHint = 'Zoom in to a day to see what was logged.';
  static const chartHint = 'Drag to go back. Hold to read a value.';
  static const scoreHint = 'How it is worked out';
  static const backToNow = 'Now';
  static const emptyToday = 'Nothing logged yet today.';
  static const emptyPastDay = 'Nothing logged on this day.';
  static const windowLabel = 'Chart time range';
  static const logAction = 'Log a meal or activity';

  static const noSourceTitle = 'No glucose source';
  static const noSourceBody = 'Connect a source to see your readings here.';
  static const noSourceAction = 'Connect a source';

  static const noDataTitle = 'No readings yet';
  static const noDataBody =
      'Readings appear here as soon as your source shares them.';

  static const metricInRange = 'In range';
  static const metricAverage = 'Average';
  static const metricRises = 'Rises';
  static const metricRise = 'Rise';
  static const metricAbove = 'Above range';
  static const noValue = '–';

  static const unloggedRiseTitle = 'Rise, nothing logged';

  static String trend(Trend? t) => switch (t) {
    Trend.risingFast => 'Rising fast',
    Trend.rising => 'Rising',
    Trend.flat => 'Steady',
    Trend.falling => 'Falling',
    Trend.fallingFast => 'Falling fast',
    null => 'No trend',
  };

  /// The words before the source on the status line.
  static String band(GlucoseBand b) => switch (b) {
    GlucoseBand.veryLow || GlucoseBand.low => 'Below range',
    GlucoseBand.inRange => 'In range',
    GlucoseBand.high || GlucoseBand.veryHigh => 'Above range',
  };

  /// "2 min ago", or "Last updated 18 min ago" once the reading is stale.
  static String readingAge(DateTime readingTime, DateTime now, bool stale) {
    if (!stale) return formatAgo(readingTime, now);
    final age = now.difference(readingTime);
    if (age.inMinutes < 60) return 'Last updated ${age.inMinutes} min ago';
    return 'Last updated at ${formatClock(readingTime)}';
  }

  /// "40m", "1h 20m", "0m".
  static String duration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes - h * 60;
    if (h == 0) return '${m}m';
    if (m == 0) return '${h}h';
    return '${h}h ${m}m';
  }

  /// "+72" in the person's unit.
  static String delta(double mgdl, GlucoseUnit unit) =>
      '${mgdl >= 0 ? '+' : '−'}${unit.format(mgdl.abs())}';

  /// "Rose +72 to 187 · above range for 40 min".
  static String riseLine(
    double riseMgdl,
    double peakMgdl,
    Duration above,
    GlucoseUnit unit,
  ) {
    final base = 'Rose ${delta(riseMgdl, unit)} to ${unit.format(peakMgdl)}';
    if (above.inMinutes < 1) return base;
    return '$base · above range for ${above.inMinutes} min';
  }

  static const noRise = 'No notable rise';
  static const noRiseYet = 'No notable rise so far';

  static const unloggedRiseHint = 'Tap to log what happened';

  static String activity(ActivityKind k) => switch (k) {
    ActivityKind.walk => 'Walk',
    ActivityKind.run => 'Run',
    ActivityKind.cycle => 'Cycling',
    ActivityKind.swim => 'Swim',
    ActivityKind.strength => 'Strength',
    ActivityKind.yoga => 'Yoga',
    ActivityKind.other => 'Activity',
  };

  static String minutes(Duration d) => '${d.inMinutes} min';

  /// The line under an activity imported from Apple Health or Health
  /// Connect.
  static String importedMinutes(Duration d) => '${minutes(d)} · Imported';

  static const note = 'Note';

  static const sleepTitle = 'Sleep';

  /// How often a night's sleep was interrupted: "Woke once", "Woke 3
  /// times".
  static String wokeTimes(int n) => n == 1 ? 'Woke once' : 'Woke $n times';

  /// The line under a night's sleep: "23:40 – 06:55 · 7h 10m asleep ·
  /// Woke 3 times · 98 to 130 mg/dL". The wake-ups only when there were
  /// any, the range only with readings.
  static String sleepLine(
    DateTime start,
    DateTime end,
    Duration asleep,
    double? lowMgdl,
    double? highMgdl,
    GlucoseUnit unit, {
    int wakeUps = 0,
  }) {
    final parts = [
      '${formatClock(start)} – ${formatClock(end)}',
      '${duration(asleep)} asleep',
      if (wakeUps > 0) wokeTimes(wakeUps),
      if (lowMgdl != null && highMgdl != null)
        '${unit.format(lowMgdl)} to ${unit.format(highMgdl)} ${unit.label}',
    ];
    return parts.join(' · ');
  }

  static const stepsTitle = 'Steps';

  /// "6,240", with a comma every three digits.
  static String count(int n) {
    final digits = n.abs().toString();
    final out = StringBuffer(n < 0 ? '-' : '');
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
      out.write(digits[i]);
    }
    return out.toString();
  }

  /// The line under the day's steps: "6,240 so far · Most from 12:00 to
  /// 13:00", or "8,120 in the day" for a past day. The busiest hour only
  /// when it is a whole hour of the day.
  static String stepsLine(
    int total, {
    required bool soFar,
    DateTime? busiestFrom,
  }) {
    final base = '${count(total)} ${soFar ? 'so far' : 'in the day'}';
    if (busiestFrom == null) return base;
    final to = busiestFrom.add(const Duration(hours: 1));
    return '$base · Most from ${formatClock(busiestFrom)} to ${formatClock(to)}';
  }

  /// A meal's line with the steps taken after it: "Rose +40 to 150 ·
  /// 1,240 steps after". Unchanged when [steps] is null.
  static String withStepsAfter(String line, int? steps) => steps == null
      ? line
      : '$line · ${count(steps)} ${steps == 1 ? 'step' : 'steps'} after';

  /// The line under the day row: the highest and lowest reading of the
  /// day in view, "High 164 at 19:50 · Low 100 at 01:05". Short enough
  /// for one line, so the chart under it never moves.
  static String dayRange(
    double highMgdl,
    DateTime highAt,
    double lowMgdl,
    DateTime lowAt,
    GlucoseUnit unit,
  ) =>
      'High ${unit.format(highMgdl)} at ${formatClock(highAt)} · '
      'Low ${unit.format(lowMgdl)} at ${formatClock(lowAt)}';

  /// The same for a week: "High 212 on Sat · Low 64 today".
  static String spanRange(
    double highMgdl,
    DateTime highAt,
    double lowMgdl,
    DateTime lowAt,
    GlucoseUnit unit,
    DateTime now,
  ) {
    final today = startOfDay(now.toLocal());
    String on(DateTime t) {
      final day = startOfDay(t.toLocal());
      final label = dayLabel(day, today);
      return label == todayLabel || label == 'Yesterday'
          ? label.toLowerCase()
          : 'on ${_weekdays[day.weekday - 1]}';
    }

    return 'High ${unit.format(highMgdl)} ${on(highAt)} · '
        'Low ${unit.format(lowMgdl)} ${on(lowAt)}';
  }

  /// In place of the high and low when the day in view has no readings.
  static const noReadings = 'No readings';

  /// "24 – 30 Nov" or "28 Nov – 4 Dec": the days a week-long chart shows.
  /// Both arguments are local dates.
  static String spanLabel(DateTime first, DateTime last) {
    final a = '${first.day}', b = '${last.day} ${_months[last.month - 1]}';
    if (first.month == last.month) return '$a – $b';
    return '$a ${_months[first.month - 1]} – $b';
  }

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  static const _weekdaysLong = [
    'Monday', 'Tuesday', 'Wednesday', 'Thursday', //
    'Friday', 'Saturday', 'Sunday',
  ];
  static const _monthsLong = [
    'January', 'February', 'March', 'April', 'May', 'June', //
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  /// The line at the top of Home: "Monday 30 November", local.
  static String dateLine(DateTime now) {
    final l = now.toLocal();
    return '${_weekdaysLong[l.weekday - 1]} ${l.day} '
        '${_monthsLong[l.month - 1]}';
  }

  /// "Today", "Yesterday", "Sat 28 Nov", or "Sat 28 Nov 2025" in another
  /// year. Both arguments are local dates.
  static String dayLabel(DateTime day, DateTime today) {
    final days = DateTime.utc(
      today.year,
      today.month,
      today.day,
    ).difference(DateTime.utc(day.year, day.month, day.day)).inDays;
    if (days == 0) return todayLabel;
    final base =
        '${_weekdays[day.weekday - 1]} ${day.day} ${_months[day.month - 1]}';
    if (days == 1) return 'Yesterday';
    return day.year == today.year ? base : '$base ${day.year}';
  }

  /// The label of the row above the chart: "Today · Mon 30 Nov",
  /// "Yesterday · Sun 29 Nov", "Sat 28 Nov". Both arguments are local
  /// dates.
  static String dayRowLabel(DateTime day, DateTime today) {
    final label = dayLabel(day, today);
    if (label != todayLabel && label != 'Yesterday') return label;
    return '$label · ${_weekdays[day.weekday - 1]} ${day.day} '
        '${_months[day.month - 1]}';
  }

  /// A label of the chart's time grid: "09:00", or "28 Nov" at a local
  /// midnight.
  static String tick(DateTime t) {
    final l = t.toLocal();
    if (l.hour == 0 && l.minute == 0) return '${l.day} ${_months[l.month - 1]}';
    return formatClock(t);
  }

  /// "3 hours" or "7 days".
  static String _span(int hours) =>
      hours < 48 ? '$hours hours' : '${hours ~/ 24} days';

  /// What a screen reader says for the chart.
  static String chartSummary({
    String? until,
    String? day,
    required int hours,
    required String? now,
    required String trend,
    required String? peak,
    required DateTime? peakAt,
  }) {
    final parts = [
      if (day != null)
        'Glucose, $day.'
      else if (until == null)
        'Glucose, last ${_span(hours)}.'
      else
        'Glucose, ${_span(hours)} to $until.',
    ];
    if (now != null && until == null && day == null) {
      parts.add('Now $now, ${trend.toLowerCase()}.');
    }
    if (peak != null && peakAt != null) {
      parts.add('Peak $peak at ${formatClock(peakAt)}.');
    }
    if (peak == null) parts.add('No readings.');
    return parts.join(' ');
  }

  /// The time of a scrubbed reading, where the trend usually is.
  static String scrubTime(DateTime t) => formatClock(t);

  /// The line under a scrubbed reading: "Above range · Sat 28 Nov".
  static String scrubLine(GlucoseBand b, String day) => '${band(b)} · $day';
}
