import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:steady_features/steady_features.dart';
import 'package:steady_ui/steady_ui.dart';

import '../../app/dependencies.dart';
import '../../l10n/gen/app_localizations.dart';
import '../../app/routes.dart';
import '../shell/page.dart';
import '../sources/rows.dart';
import '../learn/read_suggestion.dart';
import 'metric_info_sheet.dart';
import 'share_sheet.dart';

/// The Insights tab: Week, Month or 90 days, with arrows to step back. It
/// opens on this week so far. Each page shows time in range against the
/// period before, the numbers with theirs, the week-by-week bars on the
/// 90-day page, patterns, the typical day and overnight. Share makes the
/// glucose report, the last 14 days by default. Everything shown comes
/// formatted from [InsightsCubit].
class InsightsTab extends StatelessWidget {
  const InsightsTab({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return BlocBuilder<InsightsCubit, InsightsState>(
      builder: (context, state) {
        final cubit = context.read<InsightsCubit>();
        final report = context.watch<ReportCubit>();
        final view = state.view;
        return SteadyPage(
          title: l.tabInsightsTitle,
          showBack: false,
          actions: [
            if (view != null && view.hasData)
              report.state.sharing
                  ? const SizedBox.square(
                      dimension: 44,
                      child: CupertinoActivityIndicator(),
                    )
                  : SteadyIconButton(
                      key: const Key('insights.share'),
                      glyph: SteadyGlyph.share,
                      semanticLabel: Templates.reportLink,
                      onPressed: () => _share(context, view),
                    ),
          ],
          children: [
            SegmentedPicker<InsightsPeriod>(
              key: const Key('insights.period'),
              semanticLabel: Templates.insightsPeriod,
              options: [
                for (final p in InsightsPeriod.values)
                  SegmentOption(p, p.label),
              ],
              selected: state.period,
              onChanged: (p) {
                report.clearError();
                cubit.select(p);
              },
            ),
            if (report.state.shareError case final error?) ...[
              const SizedBox(height: 12),
              ErrorBanner(
                key: const Key('insights.shareError'),
                message: error,
              ),
            ],
            if (view == null)
              const Padding(
                padding: EdgeInsets.only(top: 48),
                child: LoadingState(),
              )
            else ...[
              SizedBox(height: context.steady.space.l + 2),
              DayPager(
                key: const Key('insights.pager'),
                compact: true,
                dateLine: view.dates,
                dayName: view.title,
                previousLabel: view.earlierLabel,
                nextLabel: view.laterLabel,
                onPrevious: () {
                  report.clearError();
                  cubit.earlier();
                },
                onNext: view.page.isCurrent
                    ? null
                    : () {
                        report.clearError();
                        cubit.later();
                      },
              ),
              if (!view.hasData)
                ..._empty(context, view)
              else
                ..._content(context, view),
            ],
          ],
        );
      },
    );
  }

  Future<void> _share(BuildContext context, InsightsView view) async {
    final report = context.read<ReportCubit>();
    final name = context.read<SettingsCubit>().state.settings.reportName;
    final rating = AppScope.of(context).rating;
    final chosen = await showShareSheet(
      context,
      options: shareOptions(view, report.inputs.clock()),
      reportName: name,
    );
    if (chosen == null) return;
    // A finished share is a good moment to ask a regular for a rating.
    if (await report.share(chosen.period)) await rating.reportShared();
  }

  List<Widget> _empty(BuildContext context, InsightsView view) => [
    const SizedBox(height: 24),
    EmptyState(
      key: const Key('insights.empty'),
      title: Templates.insightsEmpty,
      message: view.basis,
    ),
    // Something to read while the numbers are not there yet.
    const ReadSuggestionRow(
      place: 'insights',
      triggers: [ReadTrigger.noData, ReadTrigger.firstWeek],
      padding: EdgeInsets.only(top: 16),
    ),
    const SizedBox(height: 16),
    Disclaimer(view.footer),
  ];

  List<Widget> _content(BuildContext context, InsightsView view) {
    final t = context.steady;
    final c = t.colors;
    final tir = view.timeInRange;
    final cubit = context.read<InsightsCubit>();
    final legend = t.type.caption.copyWith(
      fontWeight: FontWeight.w400,
      letterSpacing: 0,
      color: c.labelTertiary,
    );
    void info(InsightsMetric m) => showMetricInfo(context, view.info(m));
    return [
      SizedBox(height: t.space.l),
      Pressable(
        key: const Key('insights.tir'),
        minSize: 0,
        onTap: () => info(InsightsMetric.timeInRange),
        semanticLabel: '${view.timeInRangeSemantics}. ${Templates.tileHint}',
        excludeChildSemantics: true,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.end,
          runSpacing: t.space.xs,
          children: [
            Text.rich(
              TextSpan(
                text: view.timeInRangeValue,
                children: [
                  TextSpan(
                    text: ' %',
                    style: t.type.title2.copyWith(
                      fontWeight: FontWeight.w300,
                      color: c.labelSecondary,
                    ),
                  ),
                ],
              ),
              style: t.type.statLarge.copyWith(color: c.labelPrimary),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                view.rangeCaption,
                style: t.type.footnote.copyWith(color: c.labelTertiary),
              ),
            ),
          ],
        ),
      ),
      if (view.comparison case final comparison?) ...[
        SizedBox(height: t.space.xs),
        ChangeLine(
          comparison,
          key: const Key('insights.change'),
          direction: switch (view.change!) {
            RangeChange.up => ChangeDirection.up,
            RangeChange.down => ChangeDirection.down,
            RangeChange.same => ChangeDirection.same,
          },
        ),
      ],
      SizedBox(height: t.space.m + 2),
      // The number above and the legend below already say what the bar
      // shows; a screen reader would only hear the same line twice.
      ExcludeSemantics(
        child: TimeInRangeBar(
          semanticLabel: view.timeInRangeSemantics,
          breakdown: TimeInRangeBreakdown(
            veryLow: tir.veryLow,
            low: tir.low,
            inRange: tir.inRange,
            high: tir.high,
            veryHigh: tir.veryHigh,
          ),
        ),
      ),
      SizedBox(height: t.space.s + 2),
      _Legend(view.legend, style: legend),
      if (view.rangeGoal != null) ...[
        SizedBox(height: t.space.s),
        Text(view.rangeGoal!, key: const Key('insights.goal'), style: legend),
      ],
      if (view.earlyEstimate != null) ...[
        SizedBox(height: t.space.m),
        Text(
          view.earlyEstimate!,
          key: const Key('insights.early'),
          style: t.type.footnote.copyWith(color: c.labelTertiary),
        ),
      ],
      SizedBox(height: t.space.l + 2),
      Panel(
        children: [
          MetricStrip(
            framed: false,
            tiles: [
              for (final m in view.metrics)
                MetricTile(
                  value: m.value,
                  suffix: m.suffix,
                  label: m.label,
                  note: m.previous,
                ),
            ],
            tileKeys: [
              for (final m in view.metrics)
                Key('insights.metric.${m.metric.name}'),
            ],
            tapHint: Templates.tileHint,
            onTileTap: (i) => info(view.metrics[i].metric),
          ),
        ],
      ),
      if (view.weeks.isNotEmpty) ...[
        const SectionHeader(Templates.sectionWeeks),
        Builder(
          builder: (context) => WeekBars(
            key: const Key('insights.weeks'),
            bars: [
              for (final w in view.weeks)
                WeekBarData(
                  value: w.value,
                  fraction: w.fraction,
                  label: w.label,
                  semanticLabel: w.semantics,
                  current: w.current,
                ),
            ],
            barKeys: [
              for (var i = 0; i < view.weeks.length; i++)
                Key('insights.week.$i'),
            ],
            // Opens the week and goes back to the top, where it starts.
            onTap: (i) {
              cubit.open(view.weeks[i].page);
              Scrollable.maybeOf(context)?.position.animateTo(
                0,
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOut,
              );
            },
          ),
        ),
        SizedBox(height: t.space.s),
        Text(
          Templates.weeksHint,
          style: t.type.footnote.copyWith(color: c.labelTertiary),
        ),
      ],
      const SectionHeader(Templates.sectionPatterns),
      if (view.patterns.isEmpty)
        const InsightSentence(Templates.patternsNone)
      else
        Panel(
          children: [
            for (final (i, p) in view.patterns.indexed)
              PatternRow(
                key: Key('insights.pattern.$i'),
                title: p.title,
                subtitle: p.body,
                framed: false,
              ),
          ],
        ),
      const SectionHeader(Templates.sectionTypicalDay),
      if (view.hasAgp)
        AgpChart(
          key: const Key('insights.agp'),
          percentiles: AgpPercentiles([
            for (final b in view.agp)
              AgpBucket(
                minuteOfDay: b.minuteOfDay,
                p5: b.p5,
                p25: b.p25,
                p50: b.p50,
                p75: b.p75,
                p95: b.p95,
              ),
          ]),
          band: RangeBand(low: view.range.low, high: view.range.high),
          bandLabels: view.agpBandLabels,
          timeLabels: view.agpTimeLabels,
          semanticLabel: view.agpSemantics,
        )
      else
        const InsightSentence(Templates.typicalDayNone),
      const SectionHeader(Templates.sectionOvernight),
      InsightSentence(
        view.overnight ?? Templates.overnightNone,
        key: const Key('insights.overnight'),
      ),
      ReadSuggestionRow(
        place: 'insights',
        triggers: view.readTriggers,
        padding: EdgeInsets.only(top: t.space.m),
      ),
      const _WhereFrom(),
      SizedBox(height: t.space.l),
      Disclaimer('${view.basis} ${view.footer}'),
    ];
  }
}

/// "Where this comes from": the glucose source (and Apple Health when it
/// brought older history), the activity kinds that came from Apple
/// Health, and a way to Settings, where sources are chosen.
class _WhereFrom extends StatelessWidget {
  const _WhereFrom();

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final where = insightsSources(
      sources: context.watch<SourcesCubit>().state,
      arrivals: context.watch<HealthArrivalsCubit>().state,
      store: AppScope.of(context).healthStoreName,
    );
    return Padding(
      padding: EdgeInsets.only(top: t.space.s),
      child: GroupedSection(
        key: const Key('insights.sources'),
        header: DataSourcesCopy.whereHeader,
        footer: DataSourcesCopy.workedOut,
        children: [
          if (where.glucose case final glucose?)
            ValueRow(
              title: DataSourcesCopy.glucose,
              subtitle: where.olderFrom,
              value: glucose,
            ),
          if (where.activity case final activity?)
            ValueRow(title: activity.kinds, value: activity.store),
          GroupedRow(
            key: const Key('insights.sources.link'),
            title: DataSourcesCopy.link,
            trailing: const GroupedChevron(),
            onTap: () => context.go(Routes.settings),
          ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend(this.shares, {required this.style});

  final List<String> shares;
  final TextStyle style;

  static const _bands = [
    GlucoseBand.veryLow,
    GlucoseBand.low,
    GlucoseBand.high,
    GlucoseBand.veryHigh,
  ];

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final c = t.colors;
    Widget entry(int i) => Row(
      key: Key('insights.legend.${_bands[i].name}'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            color: c.forBandAmount(_bands[i]),
            shape: BoxShape.circle,
          ),
        ),
        SizedBox(width: t.space.xs + 1),
        Text(shares[i], style: style),
      ],
    );
    Widget group(List<int> items, WrapAlignment alignment) => Wrap(
      alignment: alignment,
      spacing: t.space.m,
      runSpacing: t.space.xxs,
      children: [for (final i in items) entry(i)],
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: group(const [0, 1], WrapAlignment.start)),
        SizedBox(width: t.space.m),
        Expanded(child: group(const [2, 3], WrapAlignment.end)),
      ],
    );
  }
}
