import 'package:meta/meta.dart';
import 'package:steady_core/steady_core.dart';

import '../copy/formats.dart';
import '../copy/insight_copy.dart';
import '../copy/shell_copy.dart';
import '../learn/read_triggers.dart';
import 'chart_viewport.dart';
import 'today_copy.dart';

/// What the Today screen is showing.
enum TodayStatus {
  /// The first load has not finished.
  loading,

  /// No glucose source is connected.
  noSource,

  /// A source is connected but nothing has been stored yet.
  noData,

  /// There is at least one reading.
  ready,
}

/// The chart's time span, picked with the segmented control.
enum TodayWindow {
  h3(3),
  h6(6),
  h12(12),
  h24(24),
  d7(168);

  const TodayWindow(this.hours);
  final int hours;

  Duration get duration => Duration(hours: hours);

  /// "3H", "6H", ... "7D".
  String get label => hours < 48 ? '${hours}H' : '${hours ~/ 24}D';
}

/// The reading under the finger while it rests on the chart. It takes the
/// place of the newest reading in the same spot, so nothing moves.
@immutable
final class TodayScrub {
  const TodayScrub({
    required this.readout,
    required this.day,
    required this.line,
  });

  /// The value, unit and band; its trend label is the time, e.g. "08:20".
  final TodayReadout readout;

  /// "Today", "Yesterday" or "Sat 28 Nov".
  final String day;

  /// The line under it: "Above range · Sat 28 Nov".
  final String line;

  @override
  bool operator ==(Object other) =>
      other is TodayScrub &&
      other.readout.value == readout.value &&
      other.readout.trendLabel == readout.trendLabel &&
      other.line == line;

  @override
  int get hashCode => Object.hash(readout.value, readout.trendLabel, line);
}

/// Day summaries already worked out for one load of readings, by the
/// start of the local day. Dragging the chart rebuilds the state on every
/// frame; this keeps that to a lookup. The Cubit starts a new one whenever
/// readings, settings or the time change.
final class TodayCache {
  final _days = <int, DaySummary>{};

  DaySummary day(
    GlucoseSeries series,
    DateTime at,
    DateTime now,
    TargetRange range,
  ) => _days.putIfAbsent(
    localDay(at).start.millisecondsSinceEpoch,
    () => DaySummary.of(series, at, clock: () => now, range: range),
  );
}

/// The newest reading, formatted.
@immutable
final class TodayReadout {
  const TodayReadout({
    required this.value,
    required this.unitLabel,
    required this.trend,
    required this.trendLabel,
    required this.band,
  });

  /// e.g. "115" or "6.4".
  final String value;
  final String unitLabel;

  /// Null when the reading is stale or no trend can be told.
  final Trend? trend;
  final String trendLabel;
  final GlucoseBand band;
}

/// "In range · Apple Health · 2 min ago".
@immutable
final class TodaySourceLine {
  const TodaySourceLine({
    required this.name,
    required this.state,
    required this.detail,
    this.prefix,
  });

  final String name;

  /// The source's state, turned to [SourceState.stale] when the newest
  /// reading is older than [TodayCubit.staleAfter].
  final SourceState state;
  final String detail;
  final String? prefix;
}

/// A metric under the chart: "74 %" over "IN RANGE".
@immutable
final class TodayMetric {
  const TodayMetric({required this.value, required this.label, this.suffix});

  final String value;
  final String? suffix;
  final String label;
}

enum TodayEventKind { meal, activity, note, sleep, steps }

/// A logged meal, activity or note drawn on the chart.
@immutable
final class TodayEvent {
  const TodayEvent({
    required this.id,
    required this.time,
    required this.kind,
    required this.label,
    this.end,
  });

  final String id;
  final DateTime time;
  final DateTime? end;
  final TodayEventKind kind;
  final String label;
}

/// A shaded rise on the chart.
@immutable
final class TodaySpike {
  const TodaySpike({
    required this.id,
    required this.start,
    required this.end,
    required this.baselineMgdl,
    required this.peakMgdl,
  });

  final String id;
  final DateTime start;
  final DateTime end;
  final double baselineMgdl;
  final double peakMgdl;
}

/// One row of today's list: a logged moment, or a rise nothing explains.
@immutable
final class TodayMoment {
  const TodayMoment({
    required this.id,
    required this.time,
    required this.kind,
    required this.title,
    required this.subtitle,
    this.entryId,
    this.delta,
    this.band,
    this.at,
  });

  final String id;

  /// When an unlogged rise began: the time a new entry for it starts with.
  final DateTime? at;

  /// e.g. "07:35".
  final String time;
  final TodayEventKind kind;
  final String title;
  final String subtitle;

  /// The log entry the row opens, or null for an unlogged rise.
  final String? entryId;

  /// e.g. "+72".
  final String? delta;

  /// The band of the peak after a meal, when there was a rise.
  final GlucoseBand? band;

  bool get isUnloggedRise => entryId == null && kind == TodayEventKind.meal;

  /// A night's sleep from the health store: nothing to open.
  bool get isSleep => kind == TodayEventKind.sleep;

  /// Read from the health store (sleep, the day's steps): nothing to open.
  bool get readOnly =>
      kind == TodayEventKind.sleep || kind == TodayEventKind.steps;
}

/// Today's day score so far, always with its parts.
@immutable
final class TodayScore {
  const TodayScore({
    required this.title,
    required this.value,
    required this.parts,
    required this.info,
    this.unavailable,
    this.fraction,
    this.basis,
  });

  /// How much of the day the score covers, "from 13 h of readings", shown after
  /// the title, or
  /// null when there is no score. The score counts only time with readings.
  final String? basis;

  /// What the score is, for the sheet that opens from its row.
  final InsightText info;

  /// The score as 0 to 1, or null when there is none yet.
  final double? fraction;

  /// "Day score".
  final String title;

  /// "82", or "–" when there is too little data.
  final String value;

  /// Each part with its value and points, e.g. "Time in range 74%, 44 of 60".
  final List<LabeledValue> parts;

  /// Why there is no score yet, when [value] is a dash.
  final String? unavailable;

  /// One line for the parts: "Time in range 74% · Steadiness 80% · ...".
  /// The points of each part are in [parts], for the screen reader.
  String get detail =>
      unavailable ?? parts.map((p) => '${p.label} ${p.value}').join(' · ');

  /// [detail] for the screen: one part per line, never broken inside a
  /// part ("Meals 1 / of 1" would read as two things).
  String get detailForDisplay =>
      unavailable ??
      parts
          .map((p) => '${p.label} ${p.value}'.replaceAll(' ', '\u00A0'))
          .join('\n');

  /// The same with each part's points: "Time in range 74%, 44 of 60. ...".
  String get spokenDetail =>
      unavailable ??
      parts
          .map(
            (p) =>
                '${p.label} ${p.value}${p.note == null ? '' : ', ${p.note}'}',
          )
          .join('. ');

  /// "Day score 82, from 13 h of readings. Time in range 74%, 44 of 60."
  String get spokenLabel =>
      '$title $value${basis == null ? '' : ', $basis'}. $spokenDetail';
}

/// Everything the Today chart draws.
@immutable
final class TodayChart {
  const TodayChart({
    required this.window,
    required this.series,
    required this.events,
    required this.spikes,
    required this.summary,
    this.scaleTop = 220,
  });

  final TimeRange window;
  final PlotSeries series;

  /// The top of the glucose scale in mg/dL. It comes from the last two
  /// weeks as well as the window, so it holds still while the chart is
  /// dragged from one day to the next.
  final double scaleTop;
  final List<TodayEvent> events;
  final List<TodaySpike> spikes;

  /// Screen reader text for the whole chart.
  final String summary;
}

@immutable
final class TodayState {
  const TodayState({
    required this.status,
    required this.window,
    required this.now,
    this.unit = GlucoseUnit.mgdl,
    this.range = TargetRange.standard,
    this.readout,
    this.source,
    this.sentence,
    this.chart,
    this.metrics = const [],
    this.moments = const [],
    this.score,
    this.scrub,
    this.isLive = true,
    this.canGoBack = false,
    this.dayLabel = TodayCopy.todayLabel,
    this.dayIsToday = true,
    this.emptyDay,
    this.readTriggers = const [],
    this.logTime,
    this.showChartHint = false,
  });

  factory TodayState.loading(DateTime now, TodayWindow window) =>
      TodayState(status: TodayStatus.loading, window: window, now: now);

  final TodayStatus status;
  final TodayWindow window;
  final DateTime now;
  final GlucoseUnit unit;
  final TargetRange range;
  final TodayReadout? readout;
  final TodaySourceLine? source;

  /// The highest and lowest reading of the day (or week) in view, on one
  /// line; never null once there is data, so the row keeps its place.
  final String? sentence;
  final TodayChart? chart;
  final List<TodayMetric> metrics;

  /// Newest first.
  final List<TodayMoment> moments;

  final TodayScore? score;

  /// The reading under the finger while it is on the chart.
  final TodayScrub? scrub;

  /// True while the chart's right edge is now.
  final bool isLive;

  /// Whether there are earlier readings to scroll or step back to.
  final bool canGoBack;

  /// The day the metrics, score and moments are about: "Today",
  /// "Yesterday" or "Sat 28 Nov".
  final String dayLabel;
  final bool dayIsToday;

  /// What to say when nothing is logged on the day in view.
  final String? emptyDay;

  /// What today shows that a read could be about (see [ReadTrigger]),
  /// most pressing first.
  final List<String> readTriggers;

  /// The time a new log entry starts with while a past day is in view
  /// (its noon); null means now.
  final DateTime? logTime;

  /// Whether to say how the chart is moved and read. True until it has
  /// been done once.
  final bool showChartHint;

  /// Whether the chart shows a week: the numbers are then about the whole
  /// span, there is no day score, and the steps are a week long.
  bool get isWeek => window == TodayWindow.d7;

  String get earlierLabel =>
      isWeek ? TodayCopy.earlierWeek : TodayCopy.earlierDay;
  String get laterLabel => isWeek ? TodayCopy.laterWeek : TodayCopy.laterDay;

  bool get isStale => source?.state == SourceState.stale;

  /// "Monday 30 November", the line at the top of the screen.
  String get dateLine => TodayCopy.dateLine(now);

  /// A glucose value in the person's unit, for chart labels.
  String formatValue(double mgdl) => unit.format(mgdl);

  /// A local time of day, for chart labels.
  String formatTime(DateTime t) => formatClock(t);

  /// A label under the chart's time grid: the time of day, or the date at
  /// a local midnight ("28 Nov").
  String formatTick(DateTime t) => TodayCopy.tick(t);

  TodayState withScrub(TodayScrub? scrub) => TodayState(
    status: status,
    window: window,
    now: now,
    unit: unit,
    range: range,
    readout: readout,
    source: source,
    sentence: sentence,
    chart: chart,
    metrics: metrics,
    moments: moments,
    score: score,
    scrub: scrub,
    isLive: isLive,
    canGoBack: canGoBack,
    dayLabel: dayLabel,
    dayIsToday: dayIsToday,
    emptyDay: emptyDay,
    readTriggers: readTriggers,
    logTime: logTime,
    showChartHint: showChartHint,
  );
}

/// Inputs to [buildTodayState], gathered by the Cubit.
@immutable
final class TodayInputs {
  /// How long after a meal its row counts steps: the same span Insights
  /// uses for "followed by activity".
  static const stepsAfterMeal = InsightThresholds.activityAfterMeal;

  const TodayInputs({
    required this.now,
    required this.window,
    required this.settings,
    required this.series,
    required this.entries,
    this.sourceName,
    this.sourceStatus,
    this.chartWidth = 358,
    this.staleAfter = const Duration(minutes: 15),
    this.viewport,
    this.viewSeries,
    this.earliest,
    this.cache,
    this.recentPeakMgdl,
    this.sleep = const [],
    this.steps = const [],
  });

  final DateTime now;
  final TodayWindow window;
  final AppSettings settings;

  /// Readings covering at least today so far and the chart window.
  final GlucoseSeries series;

  /// Log entries covering today and the chart window, any order.
  final List<LogEntry> entries;
  final String? sourceName;
  final SourceStatus? sourceStatus;
  final double chartWidth;
  final Duration staleAfter;

  /// Where the chart is. Null means live at [window]'s span.
  final ChartViewport? viewport;

  /// Readings covering the chart window and the day in view, when the
  /// chart has been moved outside [series]. Null means [series] has them.
  final GlucoseSeries? viewSeries;

  /// The time of the oldest stored reading: how far back the chart goes.
  final DateTime? earliest;

  /// Reused day summaries; see [TodayCache].
  final TodayCache? cache;

  /// The highest reading of the last two weeks, for a chart scale that
  /// does not change from day to day.
  final double? recentPeakMgdl;

  /// Sleep samples from the health store around the chart window and the
  /// day in view, any order; empty when sleep is not imported.
  final List<ActivitySample> sleep;

  /// Step samples from the health store covering the day in view, any
  /// order; empty when steps are not imported.
  final List<ActivitySample> steps;
}

/// The top of the chart's glucose scale for data that reaches [peakMgdl]:
/// 220 mg/dL, so the usual target band fills most of the plot, or 260,
/// 300, 400 or 500 when the data needs it. Steps, not a fit, so small
/// changes in the data never move the scale.
double chartScaleTop(double peakMgdl) {
  if (peakMgdl <= 210) return 220;
  if (peakMgdl <= 250) return 260;
  if (peakMgdl <= 300) return 300;
  if (peakMgdl <= 400) return 400;
  return 500;
}

/// How long before a rise's start a meal may be logged and still count as
/// the meal behind it, and how long after.
const _mealBefore = Duration(minutes: 30);
const _mealAfter = Duration(minutes: 30);

/// Builds the screen state from data. Pure, so it is tested directly.
TodayState buildTodayState(TodayInputs i) {
  final s = i.settings;
  final unit = s.unit;
  final range = s.targetRange;
  final now = i.now;

  if (s.activeSource == null) {
    return TodayState(
      status: TodayStatus.noSource,
      window: i.window,
      now: now,
      unit: unit,
      range: range,
    );
  }

  final latest = i.series.latest;
  final status = i.sourceStatus ?? const SourceStatus.connecting();
  final name = i.sourceName ?? '';

  if (latest == null) {
    return TodayState(
      status: TodayStatus.noData,
      window: i.window,
      now: now,
      unit: unit,
      range: range,
      source: TodaySourceLine(
        name: name,
        state: status.state,
        detail: ShellCopy.sourceState(status),
      ),
      readTriggers: const [ReadTrigger.noData, ReadTrigger.firstWeek],
    );
  }

  final stale = now.difference(latest.time) > i.staleAfter;
  final band = range.classify(latest.mgdl);
  final trend = stale ? null : i.series.currentTrend();
  final readout = TodayReadout(
    value: unit.format(latest.mgdl),
    unitLabel: unit.label,
    trend: trend,
    trendLabel: TodayCopy.trend(trend),
    band: band,
  );

  final sourceState = switch (status.state) {
    SourceState.connected when stale => SourceState.stale,
    final other => other,
  };
  final source = TodaySourceLine(
    name: name,
    state: sourceState,
    detail: status.state == SourceState.error
        ? ShellCopy.sourceState(status)
        : TodayCopy.readingAge(latest.time, now, stale),
    prefix: stale ? null : TodayCopy.band(band),
  );

  final cache = i.cache ?? TodayCache();
  final viewport = i.viewport ?? ChartViewport(span: i.window.duration);
  final view = i.viewSeries ?? i.series;
  final today = cache.day(i.series, now, now, range);
  final focus = viewport.focus(now);
  final dayIsToday = localDay(focus) == today.day;
  final day = dayIsToday ? today : cache.day(view, focus, now, range);

  // The chart.
  final window = viewport.window(now);
  final week = i.window == TodayWindow.d7;
  final windowRises = _risesIn(view, window, now, range, cache);
  // What the numbers are about: the day in view, or at 7D everything the
  // chart shows, so a week of curve never sits over one day's numbers.
  final shown = TimeRange(
    window.start,
    window.end.isAfter(now) ? now : window.end,
  );
  final stats = week ? GlucoseStats.of(view, shown, range: range) : day.stats;
  final rises = week ? windowRises : day.rises;
  final plot = buildPlotSeries(view, window: window, pixelWidth: i.chartWidth);
  final events = <TodayEvent>[
    for (final e in i.entries)
      if (_overlaps(e, window)) _event(e),
    for (final n in sleepSessions(i.sleep))
      if (n.end.isAfter(window.start) && n.start.isBefore(window.end))
        TodayEvent(
          id: n.id,
          time: n.start,
          end: n.end,
          kind: TodayEventKind.sleep,
          label: '',
        ),
  ]..sort((a, b) => a.time.compareTo(b.time));
  final spikes = <TodaySpike>[
    for (final r in windowRises)
      TodaySpike(
        id: 'rise-${r.span.start.millisecondsSinceEpoch}',
        start: r.span.start,
        end: r.span.end,
        baselineMgdl: r.baselineMgdl,
        peakMgdl: r.peakMgdl,
      ),
  ];
  final peak = plot.peak;
  // One whole local day, as the day steps show it.
  final endLocal = viewport.end?.toLocal();
  final wholeDay =
      endLocal != null &&
      i.window == TodayWindow.h24 &&
      endLocal.hour == 0 &&
      endLocal.minute == 0;
  var viewPeak = i.recentPeakMgdl ?? 0.0;
  // The last day and the window: new readings since the two weeks were
  // looked at, and an older day that went higher than them.
  for (final r in [...i.series.readings, ...view.within(window).readings]) {
    if (r.mgdl > viewPeak) viewPeak = r.mgdl;
  }
  final chart = TodayChart(
    window: window,
    scaleTop: chartScaleTop(viewPeak),
    series: plot,
    events: events,
    spikes: spikes,
    summary: TodayCopy.chartSummary(
      hours: i.window.hours,
      day: wholeDay
          ? TodayCopy.dayLabel(
              startOfDay(window.start.toLocal()),
              startOfDay(now.toLocal()),
            )
          : null,
      until: viewport.end == null
          ? null
          : '${TodayCopy.dayLabel(startOfDay(viewport.end!.toLocal()), startOfDay(now.toLocal()))}'
                ' ${formatClock(viewport.end!)}',
      now: readout.value,
      trend: readout.trendLabel,
      peak: peak == null ? null : unit.format(peak.mgdl),
      peakAt: peak?.time,
    ),
  );

  // Metrics for the day, or the week, in view.
  final tir = stats.timeInRanges;
  final above =
      (stats.timeInBands[GlucoseBand.high] ?? Duration.zero) +
      (stats.timeInBands[GlucoseBand.veryHigh] ?? Duration.zero);
  final metrics = [
    TodayMetric(
      value: stats.hasData
          ? (tir.inRange * 100).round().toString()
          : TodayCopy.noValue,
      suffix: stats.hasData ? '%' : null,
      label: TodayCopy.metricInRange,
    ),
    TodayMetric(
      value: stats.meanMgdl == null
          ? TodayCopy.noValue
          : unit.format(stats.meanMgdl!),
      label: TodayCopy.metricAverage,
    ),
    TodayMetric(
      value: rises.length.toString(),
      label: rises.length == 1 ? TodayCopy.metricRise : TodayCopy.metricRises,
    ),
    TodayMetric(
      value: stats.hasData ? TodayCopy.duration(above) : TodayCopy.noValue,
      label: TodayCopy.metricAbove,
    ),
  ];

  final moments = week
      ? const <TodayMoment>[]
      : _moments(i, view, day, rises, range, unit);
  final score = week ? null : _score(i, view, day, range, unit);
  final todayStart = today.day.start.toLocal();
  final canGoBack = viewport.canGoBack(now, i.earliest);

  final String? sentence;
  final String dayLabel;
  if (week) {
    sentence =
        _rangeSentence(
          view,
          shown,
          (hi, lo) => TodayCopy.spanRange(
            hi.mgdl,
            hi.time,
            lo.mgdl,
            lo.time,
            unit,
            now,
          ),
        ) ??
        TodayCopy.noReadings;
    dayLabel = viewport.isLive
        ? TodayCopy.lastWeekLabel
        : TodayCopy.spanLabel(
            startOfDay(window.start.toLocal()),
            startOfDay(
              window.end.subtract(const Duration(minutes: 1)).toLocal(),
            ),
          );
  } else if (dayIsToday) {
    sentence =
        _rangeSentence(
          i.series,
          TimeRange(today.day.start, now),
          (hi, lo) =>
              TodayCopy.dayRange(hi.mgdl, hi.time, lo.mgdl, lo.time, unit),
        ) ??
        TodayCopy.noReadings;
    dayLabel = TodayCopy.dayRowLabel(todayStart, todayStart);
  } else {
    sentence =
        _rangeSentence(
          view,
          day.day,
          (hi, lo) =>
              TodayCopy.dayRange(hi.mgdl, hi.time, lo.mgdl, lo.time, unit),
        ) ??
        TodayCopy.noReadings;
    dayLabel = TodayCopy.dayRowLabel(day.day.start.toLocal(), todayStart);
  }

  return TodayState(
    status: TodayStatus.ready,
    window: i.window,
    now: now,
    unit: unit,
    range: range,
    readout: readout,
    source: source,
    sentence: sentence,
    chart: chart,
    metrics: metrics,
    moments: moments,
    score: score,
    isLive: viewport.isLive,
    canGoBack: canGoBack,
    dayLabel: dayLabel,
    dayIsToday: dayIsToday,
    emptyDay: week
        ? TodayCopy.weekListHint
        : moments.isNotEmpty
        ? null
        : (dayIsToday ? TodayCopy.emptyToday : TodayCopy.emptyPastDay),
    logTime: week || dayIsToday
        ? null
        : day.day.start.add(const Duration(hours: 12)).toUtc(),
    showChartHint: !s.chartHintSeen && viewport.isLive && canGoBack,
    readTriggers: ReadTrigger.forDay(
      day: today,
      entries: i.entries,
      now: now,
      earliest: i.earliest ?? i.series.first?.time,
      current: stale ? null : band,
    ),
  );
}

TodayScore _score(
  TodayInputs i,
  GlucoseSeries series,
  DaySummary day,
  TargetRange range,
  GlucoseUnit unit,
) {
  final copy = InsightCopy(Formats(unit: unit));
  final meals = [
    for (final e in i.entries)
      if (e is MealEntry && day.day.contains(e.time)) e,
  ];
  final responses = mealResponses(meals, series, now: i.now, range: range);
  final score = DailyScore.of(day.stats, responses, range: range);
  if (score == null) {
    return TodayScore(
      title: copy.scoreTitle,
      value: TodayCopy.noValue,
      parts: const [],
      info: copy.scoreInfo(range: range),
      unavailable: copy.scoreUnavailable,
    );
  }
  return TodayScore(
    title: copy.scoreTitle,
    value: '${score.total}',
    fraction: score.total / 100,
    parts: copy.scoreParts(score, range: range),
    info: copy.scoreInfo(range: range),
    basis: copy.scoreBasis(day.stats.covered),
  );
}

bool _overlaps(LogEntry e, TimeRange w) {
  final end = e is ActivityEntry ? e.end : e.time;
  return !e.time.isAfter(w.end) && !end.isBefore(w.start);
}

TodayEvent _event(LogEntry e) => switch (e) {
  MealEntry() => TodayEvent(
    id: e.id,
    time: e.time,
    kind: TodayEventKind.meal,
    label: e.title,
  ),
  ActivityEntry() => TodayEvent(
    id: e.id,
    time: e.time,
    end: e.end,
    kind: TodayEventKind.activity,
    label: TodayCopy.activity(e.kind),
  ),
  NoteEntry() => TodayEvent(
    id: e.id,
    time: e.time,
    kind: TodayEventKind.note,
    label: TodayCopy.note,
  ),
};

/// Rises that overlap [window], found one local day at a time so a rise
/// looks the same whichever window shows it.
List<RiseEvent> _risesIn(
  GlucoseSeries series,
  TimeRange window,
  DateTime now,
  TargetRange range,
  TodayCache cache,
) {
  final out = <RiseEvent>[];
  final last = window.end.isAfter(now) ? now : window.end;
  var at = window.start;
  for (var n = 0; n < 12 && !at.isAfter(last); n++) {
    final day = cache.day(series, at, now, range);
    for (final r in day.rises) {
      if (r.span.end.isAfter(window.start) &&
          r.span.start.isBefore(window.end)) {
        out.add(r);
      }
    }
    if (!day.day.end.isAfter(at)) break;
    at = day.day.end;
  }
  return out;
}

RiseEvent? _riseAfterMeal(MealEntry meal, List<RiseEvent> rises) {
  for (final r in rises) {
    final from = r.span.start.subtract(_mealAfter);
    final to = r.span.start.add(_mealBefore);
    if (!meal.time.isBefore(from) && !meal.time.isAfter(to)) return r;
    // A rise that starts before the meal but peaks after it.
    if (meal.time.isAfter(r.span.start) && meal.time.isBefore(r.peakAt)) {
      return r;
    }
  }
  return null;
}

Duration _aboveIn(GlucoseSeries series, TimeRange span, TargetRange range) {
  final st = GlucoseStats.of(series, span, range: range);
  return (st.timeInBands[GlucoseBand.high] ?? Duration.zero) +
      (st.timeInBands[GlucoseBand.veryHigh] ?? Duration.zero);
}

List<TodayMoment> _moments(
  TodayInputs i,
  GlucoseSeries series,
  DaySummary day,
  List<RiseEvent> rises,
  TargetRange range,
  GlucoseUnit unit,
) {
  final shown = TimeRange(
    day.day.start,
    day.day.end.isAfter(i.now) ? i.now : day.day.end,
  );
  final entries = [
    for (final e in i.entries)
      // Something logged this very minute counts as well.
      if (shown.contains(e.time) || e.time.isAtSameMomentAs(shown.end)) e,
  ];
  final explained = <RiseEvent>{};
  final out = <(DateTime, TodayMoment)>[];
  for (final e in entries) {
    switch (e) {
      case MealEntry():
        final r = _riseAfterMeal(e, rises);
        if (r != null) explained.add(r);
        final recent = i.now.difference(e.time) < const Duration(hours: 2);
        out.add((
          e.time,
          TodayMoment(
            id: e.id,
            entryId: e.id,
            time: formatClock(e.time),
            kind: TodayEventKind.meal,
            title: e.title,
            subtitle: TodayCopy.withStepsAfter(
              r == null
                  ? (recent ? TodayCopy.noRiseYet : TodayCopy.noRise)
                  : TodayCopy.riseLine(
                      r.riseMgdl,
                      r.peakMgdl,
                      _aboveIn(series, r.span, range),
                      unit,
                    ),
              _stepsAfter(e, i),
            ),
            delta: r == null ? null : TodayCopy.delta(r.riseMgdl, unit),
            band: r == null ? null : range.classify(r.peakMgdl),
          ),
        ));
      case ActivityEntry():
        out.add((
          e.time,
          TodayMoment(
            id: e.id,
            entryId: e.id,
            time: formatClock(e.time),
            kind: TodayEventKind.activity,
            title: TodayCopy.activity(e.kind),
            subtitle: e.origin == EntryOrigin.health
                ? TodayCopy.importedMinutes(e.duration)
                : TodayCopy.minutes(e.duration),
          ),
        ));
      case NoteEntry():
        out.add((
          e.time,
          TodayMoment(
            id: e.id,
            entryId: e.id,
            time: formatClock(e.time),
            kind: TodayEventKind.note,
            title: e.text.split('\n').first,
            subtitle: TodayCopy.note,
          ),
        ));
    }
  }
  for (final r in rises) {
    if (explained.contains(r)) continue;
    out.add((
      r.span.start,
      TodayMoment(
        id: 'rise-${r.span.start.millisecondsSinceEpoch}',
        at: r.span.start,
        time: formatClock(r.span.start),
        kind: TodayEventKind.meal,
        title: TodayCopy.unloggedRiseTitle,
        subtitle:
            '${TodayCopy.riseLine(r.riseMgdl, r.peakMgdl, Duration.zero, unit)}'
            ' · ${TodayCopy.unloggedRiseHint}',
        delta: TodayCopy.delta(r.riseMgdl, unit),
        band: range.classify(r.peakMgdl),
      ),
    ));
  }
  // The night that ended on this day, with the glucose while asleep.
  // Apple Health writes a night as many short stages; they show as one
  // session, with the times it was interrupted.
  for (final n in sleepSessions(i.sleep)) {
    if (!n.end.isAfter(shown.start) || n.end.isAfter(shown.end)) continue;
    final night = SleepGlucose.of(series, n.blocks, range: range, until: i.now);
    out.add((
      n.end,
      TodayMoment(
        id: n.id,
        time: formatClock(n.end),
        kind: TodayEventKind.sleep,
        title: TodayCopy.sleepTitle,
        subtitle: TodayCopy.sleepLine(
          n.start,
          n.end,
          night.asleep,
          night.minMgdl,
          night.maxMgdl,
          unit,
          wakeUps: n.interruptions,
        ),
      ),
    ));
  }
  final steps = _daySteps(i.steps, shown, i.now);
  if (steps != null) out.add(steps);
  out.sort((a, b) => b.$1.compareTo(a.$1));
  return [for (final m in out) m.$2];
}

/// The steps in the [TodayInputs.stepsAfterMeal] after [meal], up to now;
/// null when no steps are imported or none were taken.
int? _stepsAfter(MealEntry meal, TodayInputs i) {
  if (i.steps.isEmpty) return null;
  var end = meal.time.add(TodayInputs.stepsAfterMeal);
  if (end.isAfter(i.now)) end = i.now;
  if (!end.isAfter(meal.time)) return null;
  final n = stepsIn(i.steps, TimeRange(meal.time, end)).round();
  return n > 0 ? n : null;
}

/// The day's steps as one row, at the end of the last hour with steps
/// (or now, while that hour runs), with the hour that had the most. Null
/// when no steps are imported for the day.
(DateTime, TodayMoment)? _daySteps(
  List<ActivitySample> samples,
  TimeRange shown,
  DateTime now,
) {
  final inDay = [
    for (final s in samples)
      if (s.kind == ActivitySampleKind.steps &&
          s.end.isAfter(shown.start) &&
          s.start.isBefore(shown.end))
        s,
  ];
  final total = stepsIn(inDay, shown).round();
  if (total <= 0) return null;
  ActivitySample? busiest;
  var last = shown.start;
  for (final s in inDay) {
    if (busiest == null || s.value > busiest.value) busiest = s;
    if (s.end.isAfter(last)) last = s.end;
  }
  if (last.isAfter(shown.end)) last = shown.end;
  final whole =
      busiest != null &&
      busiest.duration == const Duration(hours: 1) &&
      !busiest.start.isBefore(shown.start) &&
      !busiest.end.isAfter(shown.end);
  return (
    last,
    TodayMoment(
      id: 'steps-${shown.start.millisecondsSinceEpoch}',
      time: formatClock(last),
      kind: TodayEventKind.steps,
      title: TodayCopy.stepsTitle,
      subtitle: TodayCopy.stepsLine(
        total,
        soFar: !shown.end.isBefore(now),
        busiestFrom: whole ? busiest.start : null,
      ),
    ),
  );
}

/// The highest and lowest reading in [span], put into words by [say]; null
/// with fewer than two readings.
String? _rangeSentence(
  GlucoseSeries series,
  TimeRange span,
  String Function(GlucoseReading hi, GlucoseReading lo) say,
) {
  final part = series.within(span);
  if (part.length < 2) return null;
  var hi = part.readings.first, lo = part.readings.first;
  for (final r in part.readings) {
    if (r.mgdl > hi.mgdl) hi = r;
    if (r.mgdl < lo.mgdl) lo = r;
  }
  return say(hi, lo);
}
