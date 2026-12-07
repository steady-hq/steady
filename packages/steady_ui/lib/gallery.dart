/// A catalog of every component in its main states, with sample data.
/// Used by the gallery app in `example/` and by the golden tests.
library;

import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';

import 'src/chart/chart_catalog.dart';
import 'steady_ui.dart';

class CatalogEntry {
  const CatalogEntry(
    this.name,
    this.builder, {
    this.height = 120,
    this.largeHeight,
  });

  /// File-safe name, e.g. `glucose_readout_stale`.
  final String name;
  final WidgetBuilder builder;

  /// Height of the golden surface at 390 wide.
  final double height;

  /// Height at large text, when [height] x 1.7 is not enough (a layout
  /// that wraps to more rows).
  final double? largeHeight;
}

void _noop() {}

const _readout = GlucoseReadout(
  value: '115',
  unitLabel: 'mg/dL',
  trend: TrendArrow.steady,
  trendLabel: 'Steady',
  band: GlucoseBand.inRange,
);

final List<CatalogEntry> steadyCatalog = [
  CatalogEntry(
    'glucose_readout',
    (_) => const GlucoseReadoutView(
      readout: _readout,
      status: SourceStatus(
        name: 'Apple Health',
        state: SourceState.connected,
        detail: '2 min ago',
      ),
    ),
    height: 150,
  ),
  CatalogEntry(
    'glucose_readout_high_rising',
    (_) => const GlucoseReadoutView(
      readout: GlucoseReadout(
        value: '196',
        unitLabel: 'mg/dL',
        trend: TrendArrow.risingFast,
        trendLabel: 'Rising fast',
        band: GlucoseBand.high,
      ),
      status: SourceStatus(
        name: 'LibreLinkUp',
        state: SourceState.connected,
        detail: '1 min ago',
      ),
    ),
    height: 150,
  ),
  CatalogEntry(
    'glucose_readout_stale',
    (_) => const GlucoseReadoutView(
      readout: _readout,
      status: SourceStatus(
        name: 'Apple Health',
        state: SourceState.stale,
        detail: 'Last updated 22 min ago',
      ),
    ),
    height: 150,
  ),
  CatalogEntry(
    'trend_arrows',
    (_) => Row(
      children: [
        for (final t in TrendArrow.values) ...[
          TrendArrowIcon(t, size: 24),
          const SizedBox(width: 16),
        ],
      ],
    ),
    height: 60,
  ),
  CatalogEntry(
    'insight_sentence',
    (_) => const InsightSentence(
      'Back near your usual level. Lunch rose gently and settled about '
      '1 h 40 min after you ate.',
    ),
    height: 90,
  ),
  CatalogEntry(
    'segmented_picker',
    (_) => SegmentedPicker<int>(
      semanticLabel: 'Time range',
      options: const [
        SegmentOption(3, '3H'),
        SegmentOption(6, '6H'),
        SegmentOption(12, '12H'),
        SegmentOption(24, '24H'),
      ],
      selected: 12,
      onChanged: (_) {},
    ),
    height: 70,
  ),
  CatalogEntry(
    'metric_strip',
    (_) => const MetricStrip(
      tiles: [
        MetricTile(value: '81', suffix: '%', label: 'In range'),
        MetricTile(value: '131', label: 'Average'),
        MetricTile(value: '2', label: 'Spikes'),
        MetricTile(value: '25', suffix: 'm', label: 'Above'),
      ],
    ),
    height: 100,
    largeHeight: 300,
  ),
  CatalogEntry(
    'metric_strip_notes',
    (_) => const MetricStrip(
      tiles: [
        MetricTile(value: '128', label: 'Average', note: 'was 136'),
        MetricTile(value: '6.4', suffix: '%', label: 'GMI', note: 'was 6.6'),
        MetricTile(value: '24', suffix: '%', label: 'Variability'),
        MetricTile(value: '98', suffix: '%', label: 'Sensor', note: 'was 97'),
      ],
    ),
    height: 110,
    largeHeight: 320,
  ),
  CatalogEntry(
    'change_line',
    (_) => const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ChangeLine(
          'Up 4 points from last week (70%)',
          direction: ChangeDirection.up,
        ),
        SizedBox(height: 8),
        ChangeLine(
          'Down 3 points from the week before (77%)',
          direction: ChangeDirection.down,
        ),
        SizedBox(height: 8),
        ChangeLine('Same as last month (74%)', direction: ChangeDirection.same),
      ],
    ),
    height: 100,
    largeHeight: 200,
  ),
  CatalogEntry(
    'week_bars',
    (_) => WeekBars(
      onTap: (_) {},
      bars: [
        for (final (i, v) in const [
          null, null, 71, 68, 73, 75, 72, 78, 80, 77, 84, 70, 74, //
        ].indexed)
          WeekBarData(
            value: v == null ? '–' : '$v',
            fraction: v == null ? null : v / 100,
            label: i % 3 == 0 || i == 12
                ? const [
                    '7 Sep', '', '', '28 Sep', '', '', '19 Oct', //
                    '', '', '9 Nov', '', '', '30 Nov',
                  ][i]
                : '',
            semanticLabel: 'Week $i',
            current: i == 12,
          ),
      ],
    ),
    height: 160,
  ),
  CatalogEntry(
    'moment_rows',
    (_) => const Column(
      children: [
        MomentListRow(
          moment: MomentRow(
            id: '1',
            time: '07:35',
            kind: EventKind.meal,
            title: 'Oatmeal',
            subtitle: 'Peaked at 187, above range briefly',
            delta: '+76',
            band: GlucoseBand.high,
          ),
          onTap: _noop,
        ),
        MomentListRow(
          moment: MomentRow(
            id: '2',
            time: '12:45',
            kind: EventKind.meal,
            title: 'Lunch',
            subtitle: 'Peaked at 157, stayed in range',
            delta: '+50',
            band: GlucoseBand.inRange,
          ),
          onTap: _noop,
        ),
        MomentListRow(
          moment: MomentRow(
            id: '3',
            time: '13:40',
            kind: EventKind.activity,
            title: 'Walk, 30 min',
            subtitle: 'About 3,100 steps',
          ),
          onTap: _noop,
        ),
      ],
    ),
    height: 240,
  ),
  CatalogEntry(
    'link_row',
    (_) => const LinkRow(
      title: 'Dinner is your biggest rise',
      subtitle: '+68 on average, most often after pasta or rice',
      onTap: _noop,
    ),
    height: 110,
  ),
  CatalogEntry(
    'section_header',
    (_) => const SectionHeader('Meals and activity'),
    height: 60,
  ),
  CatalogEntry(
    'nav_header',
    (_) => const NavHeader(
      title: 'Today',
      actions: [
        SteadyIconButton(
          glyph: SteadyGlyph.plus,
          semanticLabel: 'Log a meal or activity',
          onPressed: _noop,
        ),
      ],
    ),
    height: 70,
  ),
  CatalogEntry(
    'day_pager',
    (_) => const DayPager(
      dateLine: '29 November',
      dayName: 'Saturday',
      onPrevious: _noop,
      onNext: _noop,
    ),
    height: 90,
  ),
  CatalogEntry(
    'period_pager',
    (_) => const DayPager(
      dateLine: '30 Nov to today',
      dayName: 'This week',
      previousLabel: 'Previous week',
      nextLabel: 'Next week',
      onPrevious: _noop,
      onNext: null,
      compact: true,
    ),
    height: 70,
  ),
  CatalogEntry(
    'tab_bar',
    (_) => Align(
      alignment: Alignment.bottomCenter,
      child: SteadyTabBar(
        items: SteadyTabItem.standard,
        index: 0,
        onTap: (_) {},
      ),
    ),
    height: 90,
  ),
  CatalogEntry(
    'grouped_section',
    (_) => GroupedSection(
      header: 'Target range',
      footer: 'If your care team gave you a different range, use theirs.',
      children: const [
        GroupedRow(title: 'Low', trailing: GroupedValue('70')),
        GroupedRow(title: 'High', trailing: GroupedValue('180')),
        GroupedRow(title: 'Units', trailing: GroupedChevron(), onTap: _noop),
      ],
    ),
    height: 230,
  ),
  CatalogEntry(
    'grouped_choice',
    (_) => const GroupedSection(
      children: [
        GroupedRow(
          title: 'Walk',
          selected: true,
          onTap: _noop,
          trailing: GroupedCheck(visible: true),
        ),
        GroupedRow(
          title: 'Run',
          selected: false,
          onTap: _noop,
          trailing: GroupedCheck(visible: false),
        ),
        GroupedRow(
          title: 'Duration',
          subtitle: '30 min',
          trailing: StepperControl(
            onDecrement: _noop,
            onIncrement: _noop,
            decrementLabel: 'Less',
            incrementLabel: 'More',
          ),
        ),
      ],
    ),
    height: 180,
  ),
  CatalogEntry(
    'text_field_rows',
    (_) => const GroupedSection(
      raised: true,
      children: [
        TextFieldRow(placeholder: 'What did you eat?', semanticLabel: 'Meal'),
        GroupedRow(
          title: 'Time',
          trailing: TimeValueChip(label: 'Now, 15:20', onTap: _noop),
        ),
        TextFieldRow(
          title: 'Carbs',
          placeholder: 'Optional',
          semanticLabel: 'Carbs in grams',
          unit: 'g',
        ),
      ],
    ),
    height: 180,
  ),
  CatalogEntry(
    'credential_fields',
    (_) => GroupedSection(
      raised: true,
      children: [
        const TextFieldRow(
          placeholder: 'Email',
          semanticLabel: 'Email',
          keyboardType: TextInputType.emailAddress,
          autofillHints: [AutofillHints.email],
        ),
        TextFieldRow(
          placeholder: 'Password',
          semanticLabel: 'Password',
          obscureText: true,
          autofillHints: const [AutofillHints.password],
          controller: TextEditingController(text: 'secret123'),
        ),
      ],
    ),
    height: 120,
  ),
  CatalogEntry(
    'chips',
    (_) => const Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ChipTag(label: 'Sleep', selected: true, onTap: _noop),
        ChipTag(label: 'Stress', selected: false, onTap: _noop),
        ChipTag(label: 'Medication', selected: false, onTap: _noop),
      ],
    ),
    height: 70,
  ),
  CatalogEntry(
    'buttons',
    (_) => const Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PrimaryButton(label: 'Continue', onPressed: _noop),
        SizedBox(height: 12),
        PrimaryButton(label: 'Continue', onPressed: null),
        SizedBox(height: 12),
        Row(
          children: [
            PlainButton(label: 'Cancel', onPressed: _noop),
            Spacer(),
            PlainButton(label: 'Save', onPressed: _noop, emphasized: true),
          ],
        ),
      ],
    ),
    height: 200,
  ),
  CatalogEntry(
    'sheet_scaffold',
    (_) => SheetScaffold(
      title: 'Log',
      onCancel: _noop,
      onSave: _noop,
      child: SegmentedPicker<String>(
        semanticLabel: 'Entry type',
        options: const [
          SegmentOption('meal', 'Meal'),
          SegmentOption('activity', 'Activity'),
          SegmentOption('note', 'Note'),
        ],
        selected: 'meal',
        onChanged: (_) {},
      ),
    ),
    height: 160,
  ),
  CatalogEntry(
    'source_status_rows',
    (_) => const GroupedSection(
      children: [
        SourceStatusRow(
          status: SourceStatus(
            name: 'Apple Health',
            state: SourceState.connected,
            detail: 'Last reading 2 min ago',
          ),
          onTap: _noop,
        ),
        SourceStatusRow(
          status: SourceStatus(
            name: 'LibreLinkUp',
            state: SourceState.error,
            detail: 'Sign-in expired',
          ),
          onTap: _noop,
        ),
        SourceStatusRow(
          status: SourceStatus(
            name: 'Libre 3 sensor',
            state: SourceState.needsSetup,
            detail: 'Not set up',
          ),
        ),
      ],
    ),
    height: 200,
  ),
  CatalogEntry(
    'time_in_range_bar',
    (_) => const TimeInRangeBar(
      semanticLabel: '74 percent in range',
      breakdown: TimeInRangeBreakdown(
        veryLow: 0,
        low: 0.01,
        inRange: 0.74,
        high: 0.21,
        veryHigh: 0.04,
      ),
    ),
    height: 40,
  ),
  CatalogEntry(
    'step_dots',
    (_) => const StepDots(count: 5, index: 2),
    height: 40,
  ),
  CatalogEntry(
    'empty_state',
    (_) => const EmptyState(
      title: 'No readings yet',
      message: 'Readings show up here once your sensor app shares them.',
      actionLabel: 'Check connection',
      onAction: _noop,
    ),
    height: 210,
  ),
  CatalogEntry(
    'loading_state',
    (_) => const LoadingState(message: 'Reading Apple Health…'),
    height: 140,
  ),
  CatalogEntry(
    'error_banner',
    (_) => const ErrorBanner(
      message: 'No new readings for 40 minutes.',
      actionLabel: 'Fix',
      onAction: _noop,
    ),
    height: 80,
  ),
  CatalogEntry(
    'disclaimer',
    (_) => const Disclaimer(
      'Based on 14 days of readings. These are patterns, not medical '
      'advice. Talk with your care team before changing treatment.',
    ),
    height: 70,
  ),
  CatalogEntry(
    'pattern_rows',
    (_) => const Column(
      children: [
        PatternRow(
          title: 'Time of day',
          subtitle:
              'Over the last 14 days, time in range was lowest between '
              '18:00 and 24:00: 52%, against 74% across the whole day.',
        ),
        PatternRow(
          title: 'Weekly summary',
          subtitle: 'One page with the numbers of a week',
          onTap: _noop,
        ),
      ],
    ),
    height: 190,
  ),
  CatalogEntry(
    'agp_chart',
    (_) => AgpChart(
      percentiles: sampleAgp(),
      band: const RangeBand(),
      bandLabels: ('70', '180'),
      timeLabels: const ['00:00', '12:00', '24:00'],
      semanticLabel: 'Typical day',
    ),
    height: 180,
  ),
  CatalogEntry(
    'agp_chart_gap',
    (_) => AgpChart(
      percentiles: sampleAgp(skip: (m) => m >= 120 && m < 300),
      band: const RangeBand(),
      bandLabels: ('3.9', '10.0'),
      timeLabels: const ['12 AM', '12 PM', '12 AM'],
      semanticLabel: 'Typical day',
    ),
    height: 180,
  ),
  CatalogEntry(
    'panel',
    (_) => const Panel(
      children: [
        MetricStrip(
          framed: false,
          tiles: [
            MetricTile(value: '81', suffix: '%', label: 'In range'),
            MetricTile(value: '131', label: 'Average'),
            MetricTile(value: '2', label: 'Spikes'),
            MetricTile(value: '25', suffix: 'm', label: 'Above'),
          ],
        ),
        LinkRow(
          framed: false,
          title: 'Weekly summary',
          subtitle: 'One page with the numbers of a week',
          onTap: _noop,
        ),
      ],
    ),
    height: 190,
    largeHeight: 440,
  ),
  CatalogEntry(
    'score_ring',
    (context) => Row(
      children: [
        for (final (value, text) in const [
          (0.82, '82'),
          (0.4, '40'),
          (1.0, '100'),
          (null, '–'),
        ]) ...[
          ScoreRing(
            value: value,
            child: Text(
              text,
              style: context.steady.type.headline.copyWith(
                color: context.steady.colors.labelPrimary,
              ),
            ),
          ),
          const SizedBox(width: 16),
        ],
      ],
    ),
    height: 80,
  ),
  CatalogEntry(
    'read_rows',
    (_) => const Column(
      children: [
        ReadRow(
          reason: 'About rises after eating',
          title: 'Why glucose rises after a meal',
          body: 'Food becomes glucose in the blood within minutes.',
          onTap: _noop,
        ),
        ReadRow(
          reason: 'About your nights',
          title: 'What a night looks like',
          body: 'Glucose usually moves less while you sleep.',
          read: true,
          onTap: _noop,
        ),
      ],
    ),
    height: 220,
  ),
  CatalogEntry(
    'progress_line',
    (_) => const Column(
      children: [
        ProgressLine(value: 0, semanticLabel: '0 of 33 read'),
        SizedBox(height: 16),
        ProgressLine(value: 12 / 33, semanticLabel: '12 of 33 read'),
        SizedBox(height: 16),
        ProgressLine(value: 1, semanticLabel: 'All 33 read'),
      ],
    ),
    height: 80,
  ),
  CatalogEntry(
    'feature_rows',
    (_) => const Column(
      children: [
        FeatureRow(
          glyph: SteadyGlyph.today,
          title: 'Your day at a glance',
          body:
              'The current reading and its trend, on a chart you can '
              'scroll back through every day.',
        ),
        FeatureRow(
          glyph: SteadyGlyph.shield,
          title: 'Private and independent',
          body: 'Your data stays on this phone.',
        ),
        FeatureRow(
          glyph: SteadyGlyph.heart,
          title: 'Not a medical device',
          body: 'It does not diagnose or treat.',
        ),
      ],
    ),
    height: 280,
  ),
  CatalogEntry(
    'sample_curve',
    (context) => Stack(
      children: [
        Positioned(
          top: -12,
          left: -16,
          right: -16,
          child: GlowBackdrop(
            color: context.steady.colors.inRangeAccent,
            height: 260,
          ),
        ),
        const SampleCurve(),
      ],
    ),
    height: 220,
  ),
  ...chartCatalog,
];

/// A made-up typical day in 15-minute buckets, the same on every run.
/// Buckets for which [skip] is true are left out.
AgpPercentiles sampleAgp({bool Function(int minute)? skip}) {
  double g(double h) =>
      118 +
      52 * math.exp(-math.pow((h - 8.8) / 1.1, 2)) +
      34 * math.exp(-math.pow((h - 13.6) / 1.3, 2)) +
      60 * math.exp(-math.pow((h - 19.8) / 1.4, 2)) -
      8 * math.exp(-math.pow((h - 4) / 2, 2));
  return AgpPercentiles([
    for (var m = 0; m < 24 * 60; m += 15)
      if (skip == null || !skip(m))
        () {
          final mid = g((m + 7.5) / 60), s = 10 + 0.38 * (mid - 110);
          return AgpBucket(
            minuteOfDay: m,
            p5: math.max(55, mid - s * 1.7),
            p25: mid - s * 0.8,
            p50: mid,
            p75: mid + s,
            p95: mid + s * 2.3,
          );
        }(),
  ]);
}

/// Renders [child] the way goldens and the gallery do: themed, 16 px side
/// padding, on the theme background.
class CatalogFrame extends StatelessWidget {
  const CatalogFrame({super.key, required this.theme, required this.child});

  final SteadyThemeData theme;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SteadyTheme(
      data: theme,
      child: ColoredBox(
        color: theme.colors.background,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: child,
        ),
      ),
    );
  }
}
