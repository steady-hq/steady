import 'package:steady_core/steady_core.dart' as core;
import 'package:steady_features/steady_features.dart';
import 'package:steady_ui/steady_ui.dart' as ui;

/// Maps Today's screen state to the design system's models. One to one:
/// nothing is computed or formatted here.

ui.GlucoseReadout uiReadout(TodayReadout r) => ui.GlucoseReadout(
  value: r.value,
  unitLabel: r.unitLabel,
  trend: uiTrend(r.trend),
  trendLabel: r.trendLabel,
  band: uiBand(r.band),
);

ui.TrendArrow uiTrend(core.Trend? t) => switch (t) {
  core.Trend.risingFast => ui.TrendArrow.risingFast,
  core.Trend.rising => ui.TrendArrow.rising,
  core.Trend.flat => ui.TrendArrow.steady,
  core.Trend.falling => ui.TrendArrow.falling,
  core.Trend.fallingFast => ui.TrendArrow.fallingFast,
  null => ui.TrendArrow.unknown,
};

ui.GlucoseBand uiBand(core.GlucoseBand b) => switch (b) {
  core.GlucoseBand.veryLow => ui.GlucoseBand.veryLow,
  core.GlucoseBand.low => ui.GlucoseBand.low,
  core.GlucoseBand.inRange => ui.GlucoseBand.inRange,
  core.GlucoseBand.high => ui.GlucoseBand.high,
  core.GlucoseBand.veryHigh => ui.GlucoseBand.veryHigh,
};

ui.SourceState uiState(core.SourceState s) => switch (s) {
  core.SourceState.needsSetup => ui.SourceState.needsSetup,
  core.SourceState.connecting => ui.SourceState.connecting,
  core.SourceState.connected => ui.SourceState.connected,
  core.SourceState.stale => ui.SourceState.stale,
  core.SourceState.error => ui.SourceState.error,
};

ui.SourceStatus uiSource(TodaySourceLine s) =>
    ui.SourceStatus(name: s.name, state: uiState(s.state), detail: s.detail);

ui.ChartPoint uiPoint(core.PlotPoint p) => ui.ChartPoint(
  time: p.time,
  mgdl: p.mgdl,
  bucketMin: p.bucketMin,
  bucketMax: p.bucketMax,
  kind: p.kind == core.ReadingKind.live
      ? ui.SampleKind.live
      : ui.SampleKind.history,
);

ui.ChartSeries uiSeries(core.PlotSeries s) => ui.ChartSeries(
  [
    for (final seg in s.segments) [for (final p in seg) uiPoint(p)],
  ],
  bridges: [for (final (a, b) in s.bridges) (uiPoint(a), uiPoint(b))],
);

ui.EventKind uiEventKind(TodayEventKind k) => switch (k) {
  TodayEventKind.meal => ui.EventKind.meal,
  TodayEventKind.activity => ui.EventKind.activity,
  TodayEventKind.note => ui.EventKind.note,
  TodayEventKind.sleep => ui.EventKind.sleep,
  // Steps are a row only, never a chart event; they read as activity.
  TodayEventKind.steps => ui.EventKind.activity,
};

ui.ChartEvent uiEvent(TodayEvent e) => ui.ChartEvent(
  id: e.id,
  time: e.time,
  end: e.end,
  kind: uiEventKind(e.kind),
  label: e.label,
);

ui.SpikeSpan uiSpike(TodaySpike s) => ui.SpikeSpan(
  id: s.id,
  start: s.start,
  end: s.end,
  baseline: s.baselineMgdl,
  peak: s.peakMgdl,
);

ui.MetricTile uiMetric(TodayMetric m) =>
    ui.MetricTile(value: m.value, suffix: m.suffix, label: m.label);

ui.MomentRow uiMoment(TodayMoment m) => ui.MomentRow(
  id: m.id,
  time: m.time,
  kind: uiEventKind(m.kind),
  title: m.title,
  subtitle: m.subtitle,
  delta: m.delta,
  band: m.band == null ? null : uiBand(m.band!),
);
