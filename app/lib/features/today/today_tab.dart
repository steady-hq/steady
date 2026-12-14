import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:steady_features/steady_features.dart';
import 'package:steady_ui/steady_ui.dart';

import '../../app/routes.dart';
import '../../l10n/gen/app_localizations.dart';
import '../insights/metric_info_sheet.dart';
import '../learn/read_suggestion.dart';
import '../shell/page.dart';
import 'today_ui.dart';

/// The Home tab: the current reading, a chart that scrolls back through
/// every stored reading, and the metrics, score and moments of the day in
/// view. All values come from [TodayCubit].
class TodayTab extends StatelessWidget {
  const TodayTab({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return BlocBuilder<TodayCubit, TodayState>(
      builder: (context, state) => SteadyPage(
        title: state.dateLine,
        semanticTitle: '${l.tabHomeTitle}, ${state.dateLine}',
        quietTitle: true,
        glow: _glow(context, state),
        showBack: false,
        actions: [
          if (state.status != TodayStatus.noSource)
            SteadyIconButton(
              key: const Key('today.log'),
              glyph: SteadyGlyph.plus,
              semanticLabel: TodayCopy.logAction,
              // On a past day the new entry starts on that day.
              onPressed: () => context.push(Routes.logNewAt(state.logTime)),
            ),
        ],
        children: switch (state.status) {
          TodayStatus.loading => const [LoadingState()],
          TodayStatus.noSource => [
            EmptyState(
              key: const Key('today.empty'),
              title: TodayCopy.noSourceTitle,
              message: TodayCopy.noSourceBody,
              actionLabel: TodayCopy.noSourceAction,
              onAction: () => context.go(Routes.sources),
            ),
          ],
          TodayStatus.noData => [
            if (state.source != null)
              SourceStatusLine(
                key: const Key('today.source'),
                status: uiSource(state.source!),
              ),
            const EmptyState(
              key: Key('today.empty'),
              title: TodayCopy.noDataTitle,
              message: TodayCopy.noDataBody,
            ),
            ReadSuggestionRow(
              place: 'home',
              triggers: state.readTriggers,
              padding: EdgeInsets.only(top: context.steady.space.l),
            ),
          ],
          TodayStatus.ready => _ready(context, state),
        },
      ),
    );
  }

  /// The wash behind the reading: the colour of its band, or none while
  /// there is no fresh reading.
  Color? _glow(BuildContext context, TodayState state) {
    final c = context.steady.colors;
    final readout = state.scrub?.readout ?? state.readout;
    // Null: the neutral wash every other page has.
    if (readout == null || (state.isStale && state.scrub == null)) return null;
    return c.forBandAmount(uiBand(readout.band));
  }

  List<Widget> _ready(BuildContext context, TodayState state) {
    final t = context.steady;
    final cubit = context.read<TodayCubit>();
    final source = state.source!;
    final chart = state.chart!;
    final scrub = state.scrub;
    final large = SteadyType.isLargeText(context);
    return [
      // While a finger rests on the chart, the reading under it takes the
      // place of the newest one, in the same boxes: nothing below moves.
      Semantics(
        liveRegion: scrub != null,
        child: scrub == null
            ? GlucoseReadoutView(
                key: const Key('today.readout'),
                readout: uiReadout(state.readout!),
                status: uiSource(source),
                statusPrefix: source.prefix,
              )
            : GlucoseReadoutView(
                key: const Key('today.scrub'),
                readout: uiReadout(scrub.readout),
                status: SourceStatus(
                  name: scrub.line,
                  state: SourceState.connecting,
                  detail: '',
                ),
                showTrend: false,
                dimmed: false,
              ),
      ),
      // The day everything below is about, above all of it.
      SizedBox(height: t.space.s),
      _DayRow(state: state),
      // The day's high and low: one line (three at the accessibility text
      // sizes), always there, so the chart under it never moves as the
      // day in view changes.
      SizedBox(
        height: _lines(context, t.type.subhead, large ? 3 : 1, min: 24),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            state.sentence ?? '',
            key: const Key('today.sentence'),
            maxLines: large ? 3 : 1,
            overflow: TextOverflow.ellipsis,
            style: t.type.subhead.copyWith(color: t.colors.labelSecondary),
          ),
        ),
      ),
      SizedBox(height: t.space.l),
      SegmentedPicker<TodayWindow>(
        key: const Key('today.window'),
        semanticLabel: TodayCopy.windowLabel,
        options: [
          for (final w in TodayWindow.values) SegmentOption(w, w.label),
        ],
        selected: state.window,
        onChanged: cubit.selectWindow,
      ),
      SizedBox(height: t.space.l),
      LayoutBuilder(
        builder: (context, box) {
          // The plot is the width minus the y-label gutter.
          final plot = box.maxWidth - 30;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) cubit.setChartWidth(plot);
          });
          return SizedBox(
            height: 252,
            child: GlucoseChart(
              key: const Key('today.chart'),
              series: uiSeries(chart.series),
              window: TimeWindow(chart.window.start, chart.window.end),
              labels: GlucoseChartLabels(
                value: state.formatValue,
                time: state.formatTime,
                tick: state.formatTick,
                summary: chart.summary,
              ),
              band: RangeBand(low: state.range.low, high: state.range.high),
              events: [for (final e in chart.events) uiEvent(e)],
              spikes: [for (final s in chart.spikes) uiSpike(s)],
              now: state.isLive ? state.now : null,
              scaleTop: chart.scaleTop,
              onScrub: cubit.scrub,
              onPan: cubit.panBy,
            ),
          );
        },
      ),
      // Always the same height, so the line going away moves nothing.
      SizedBox(
        height: _lines(
          context,
          t.type.caption,
          large ? 2 : 1,
          min: 36,
          pad: 12,
        ),
        child: state.showChartHint
            ? Center(
                child: Text(
                  TodayCopy.chartHint,
                  key: const Key('today.hint'),
                  textAlign: TextAlign.center,
                  maxLines: large ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.type.caption.copyWith(color: t.colors.labelTertiary),
                ),
              )
            : null,
      ),
      Panel(
        children: [
          MetricStrip(
            key: const Key('today.metrics'),
            framed: false,
            tiles: [for (final m in state.metrics) uiMetric(m)],
          ),
          if (state.score != null)
            _ScoreRow(key: const Key('today.score'), score: state.score!),
        ],
      ),
      SizedBox(height: t.space.m),
      Panel(
        children: [
          if (state.emptyDay != null)
            Padding(
              key: const Key('today.empty_day'),
              padding: EdgeInsets.symmetric(vertical: t.space.l),
              child: Text(
                state.emptyDay!,
                style: t.type.subhead.copyWith(color: t.colors.labelTertiary),
              ),
            ),
          for (final m in state.moments)
            MomentListRow(
              key: Key('today.moment.${m.id}'),
              moment: uiMoment(m),
              framed: false,
              // Sleep and steps come from the health store: nothing to
              // open.
              onTap: m.readOnly
                  ? null
                  : () => context.push(
                      // A rise nothing explains is logged at the time it
                      // began.
                      m.entryId == null
                          ? Routes.logNewAt(m.at)
                          : Routes.logEntry(m.entryId!),
                    ),
            ),
        ],
      ),
      ReadSuggestionRow(
        place: 'home',
        triggers: state.readTriggers,
        padding: EdgeInsets.only(top: t.space.m),
      ),
    ];
  }
}

/// The day the numbers under the chart are about, with the steps to the
/// day before and after and the way back to now. Always the same height,
/// so moving the chart never shifts what is under it.
class _DayRow extends StatelessWidget {
  const _DayRow({required this.state});

  final TodayState state;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final cubit = context.read<TodayCubit>();
    return SizedBox(
      height: _lines(context, t.type.caption, 1, min: 44, pad: 8),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                state.dayLabel.toUpperCase(),
                key: const Key('today.day'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.type.caption.copyWith(color: t.colors.labelTertiary),
              ),
            ),
          ),
          if (!state.isLive)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: t.space.s),
              child: PillButton(
                key: const Key('today.now'),
                label: TodayCopy.backToNow,
                onPressed: cubit.goLive,
              ),
            ),
          SteadyIconButton(
            key: const Key('today.earlier'),
            glyph: SteadyGlyph.chevronLeft,
            semanticLabel: state.earlierLabel,
            onPressed: state.canGoBack ? () => cubit.stepDays(-1) : null,
            size: 14,
            diameter: 30,
          ),
          SteadyIconButton(
            key: const Key('today.later'),
            glyph: SteadyGlyph.chevronRight,
            semanticLabel: state.laterLabel,
            onPressed: state.isLive ? null : () => cubit.stepDays(1),
            size: 14,
            diameter: 30,
          ),
        ],
      ),
    );
  }
}

/// "Day score ... 82" with its parts on one line under it. The score is
/// never shown without them. Tapping it says how it is worked out.
class _ScoreRow extends StatelessWidget {
  const _ScoreRow({super.key, required this.score});

  final TodayScore score;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final c = t.colors;
    return Semantics(
      container: true,
      button: true,
      excludeSemantics: true,
      label: score.spokenLabel,
      hint: TodayCopy.scoreHint,
      onTap: () => showMetricInfo(context, score.info),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => showMetricInfo(context, score.info),
        excludeFromSemantics: true,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: t.space.m),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _ScoreTitle(score: score),
                    SizedBox(height: t.space.xxs),
                    Text(
                      score.detailForDisplay,
                      style: t.type.footnote.copyWith(color: c.labelTertiary),
                    ),
                  ],
                ),
              ),
              SizedBox(width: t.space.m),
              ScoreRing(
                value: score.fraction,
                child: Text(
                  score.value,
                  textScaler: MediaQuery.textScalerOf(context)
                      .clamp(maxScaleFactor: 1.2),
                  style: t.type.headline.copyWith(color: c.labelPrimary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Day score · from 13 h of readings" on one line. When that does not fit
/// (large text), the basis goes on its own line without the dot, so the
/// title never ends in a dangling separator.
class _ScoreTitle extends StatelessWidget {
  const _ScoreTitle({required this.score});

  final TodayScore score;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final c = t.colors;
    final titleStyle = t.type.subheadEmphasis.copyWith(color: c.labelPrimary);
    final basisStyle = t.type.footnote.copyWith(color: c.labelTertiary);
    final basis = score.basis;
    if (basis == null) return Text(score.title, style: titleStyle);
    final oneLine = TextSpan(
      children: [
        TextSpan(text: score.title, style: titleStyle),
        TextSpan(text: ' · $basis', style: basisStyle),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: oneLine,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout(maxWidth: constraints.maxWidth);
        final fits = !painter.didExceedMaxLines;
        painter.dispose();
        if (fits) return Text.rich(oneLine);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(score.title, style: titleStyle),
            Text(basis, style: basisStyle),
          ],
        );
      },
    );
  }
}

/// The height of [count] lines of [style] at the context's text size, plus
/// [pad], and at least [min]: rows that keep a fixed height so the chart
/// never moves still grow with the text size.
double _lines(
  BuildContext context,
  TextStyle style,
  int count, {
  required double min,
  double pad = 2,
}) {
  final h = SteadyType.lineHeightOf(context, style) * count + pad;
  return h > min ? h : min;
}
