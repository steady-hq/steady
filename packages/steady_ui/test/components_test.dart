import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steady_ui/gallery.dart' show CatalogFrame;
import 'package:steady_ui/steady_ui.dart';

import 'helpers.dart';

void main() {
  testWidgets('segmented picker reports the tapped option', (tester) async {
    int? picked;
    await pumpThemed(
      tester,
      SegmentedPicker<int>(
        semanticLabel: 'Time range',
        options: const [SegmentOption(3, '3H'), SegmentOption(6, '6H')],
        selected: 3,
        onChanged: (v) => picked = v,
      ),
    );
    await tester.tap(find.text('6H'));
    expect(picked, 6);
    expect(
      tester.getSemantics(find.text('3H')),
      matchesSemantics(
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasSelectedState: true,
        isSelected: true,
        hasTapAction: true,
        label: '3H',
      ),
    );
  });

  testWidgets('readout speaks value, unit, trend and source', (tester) async {
    await pumpThemed(
      tester,
      const GlucoseReadoutView(
        readout: GlucoseReadout(
          value: '115',
          unitLabel: 'mg/dL',
          trend: TrendArrow.rising,
          trendLabel: 'Rising',
          band: GlucoseBand.inRange,
        ),
        status: SourceStatus(
          name: 'Apple Health',
          state: SourceState.connected,
          detail: '2 min ago',
        ),
      ),
    );
    expect(
      find.bySemanticsLabel(
        'Glucose 115 mg/dL, Rising. Apple Health, 2 min ago',
      ),
      findsOneWidget,
    );
  });

  testWidgets('readout status line takes a prefix', (tester) async {
    await pumpThemed(
      tester,
      const GlucoseReadoutView(
        readout: GlucoseReadout(
          value: '115',
          unitLabel: 'mg/dL',
          trend: TrendArrow.steady,
          trendLabel: 'Steady',
          band: GlucoseBand.inRange,
        ),
        status: SourceStatus(
          name: 'Apple Health',
          state: SourceState.connected,
          detail: '2 min ago',
        ),
        statusPrefix: 'In range',
      ),
    );
    expect(find.text('In range · Apple Health · 2 min ago'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        'Glucose 115 mg/dL, Steady. In range, Apple Health, 2 min ago',
      ),
      findsOneWidget,
    );
  });

  testWidgets('stale readout dims the numeral', (tester) async {
    final theme = SteadyThemeData.dark();
    await pumpThemed(
      tester,
      const GlucoseReadoutView(
        readout: GlucoseReadout(
          value: '115',
          unitLabel: 'mg/dL',
          trend: TrendArrow.steady,
          trendLabel: 'Steady',
          band: GlucoseBand.high,
        ),
        status: SourceStatus(
          name: 'Apple Health',
          state: SourceState.stale,
          detail: 'Last updated 22 min ago',
        ),
      ),
      theme: theme,
    );
    final text = tester.widget<Text>(find.text('115'));
    expect(text.style!.color, theme.colors.labelTertiary);
  });

  testWidgets('hero numeral caps text scale at 1.3', (tester) async {
    await pumpThemed(
      tester,
      const GlucoseReadoutView(
        readout: GlucoseReadout(
          value: '115',
          unitLabel: 'mg/dL',
          trend: TrendArrow.steady,
          trendLabel: 'Steady',
          band: GlucoseBand.inRange,
        ),
      ),
      textScale: 2,
    );
    final text = tester.widget<Text>(find.text('115'));
    expect(text.textScaler!.scale(10), 13);
  });

  testWidgets('tab bar reports index and marks the current tab', (
    tester,
  ) async {
    int? tapped;
    await pumpThemed(
      tester,
      SteadyTabBar(
        items: SteadyTabItem.standard,
        index: 0,
        onTap: (i) => tapped = i,
      ),
    );
    expect(SteadyTabItem.standard.map((i) => i.label), [
      'Home',
      'Insights',
      'Settings',
    ]);
    await tester.tap(find.byKey(const Key('tab.settings')));
    expect(tapped, 2);
    await tester.tap(find.text('Insights'));
    expect(tapped, 1);
    expect(
      tester.getSemantics(find.text('Home')),
      matchesSemantics(
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasSelectedState: true,
        isSelected: true,
        hasTapAction: true,
        label: 'Home',
      ),
    );
  });

  testWidgets('read row speaks why, title, read state and body', (
    tester,
  ) async {
    var taps = 0;
    await pumpThemed(
      tester,
      Column(
        children: [
          ReadRow(
            reason: 'About your nights',
            title: 'What a night looks like',
            body: 'Glucose usually moves less while you sleep.',
            onTap: () => taps++,
          ),
          const ReadRow(
            key: Key('done'),
            reason: 'About movement',
            title: 'After a walk',
            body: 'Muscles use glucose.',
            read: true,
          ),
        ],
      ),
      height: 400,
    );
    await tester.tap(find.text('What a night looks like'));
    expect(taps, 1);
    expect(
      find.bySemanticsLabel(
        'About your nights, What a night looks like, '
        'Glucose usually moves less while you sleep.',
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(
        'About movement, After a walk, Read, Muscles use glucose.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('progress line speaks its label and clamps its value', (
    tester,
  ) async {
    await pumpThemed(
      tester,
      const ProgressLine(value: 1.4, semanticLabel: 'All 33 read'),
    );
    expect(find.bySemanticsLabel('All 33 read'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a panel splits its children with hairlines', (tester) async {
    await pumpThemed(
      tester,
      const Panel(children: [Text('One'), Text('Two'), Text('Three')]),
    );
    final panel = find.byType(Panel);
    expect(
      find.descendant(of: panel, matching: find.byType(ColoredBox)),
      findsNWidgets(3), // the surface and two hairlines
    );
    await pumpThemed(
      tester,
      const Panel(dividers: false, children: [Text('One'), Text('Two')]),
    );
    expect(
      find.descendant(of: panel, matching: find.byType(ColoredBox)),
      findsOneWidget,
    );
  });

  testWidgets('a plain button can lead with a glyph, as Back does', (
    tester,
  ) async {
    var taps = 0;
    await pumpThemed(
      tester,
      PlainButton(
        label: 'Back',
        leading: SteadyGlyph.chevronLeft,
        onPressed: () => taps++,
      ),
    );
    final icon = tester.getRect(find.byType(SteadyIcon));
    final text = tester.getRect(find.text('Back'));
    expect(icon.right, lessThanOrEqualTo(text.left));
    await tester.tap(find.text('Back'));
    expect(taps, 1);
    expect(find.bySemanticsLabel('Back'), findsOneWidget);
  });

  testWidgets('score ring takes any value, and none', (tester) async {
    for (final v in <double?>[null, -1, 0, 0.5, 3]) {
      await pumpThemed(tester, ScoreRing(value: v, child: const Text('82')));
      expect(find.text('82'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('the sample curve and the glow are decoration only', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpThemed(
      tester,
      const Stack(
        children: [
          GlowBackdrop(color: Color(0xFF3DD6A3), height: 200),
          SampleCurve(),
        ],
      ),
    );
    final root = tester.getSemantics(find.byType(CatalogFrame));
    expect(root.label, isEmpty);
    expect(root.childrenCount, 0);
    // The glow never takes a touch meant for what is under it.
    expect(
      tester
          .hitTestOnBinding(const Offset(100, 100))
          .path
          .any((e) => e.target is RenderDecoratedBox),
      isFalse,
    );
    handle.dispose();
  });

  testWidgets('readout can hide the trend and stay the same size', (
    tester,
  ) async {
    const readout = GlucoseReadout(
      value: '115',
      unitLabel: 'mg/dL',
      trend: TrendArrow.steady,
      trendLabel: 'Steady',
      band: GlucoseBand.inRange,
    );
    await pumpThemed(tester, const GlucoseReadoutView(readout: readout));
    final live = tester.getSize(find.byType(GlucoseReadoutView));
    await pumpThemed(
      tester,
      const GlucoseReadoutView(
        readout: GlucoseReadout(
          value: '187',
          unitLabel: 'mg/dL',
          trend: TrendArrow.steady,
          trendLabel: '08:40',
          band: GlucoseBand.high,
        ),
        showTrend: false,
      ),
    );
    expect(tester.getSize(find.byType(GlucoseReadoutView)), live);
    expect(find.byType(TrendArrowIcon), findsNothing);
    expect(find.text('08:40'), findsOneWidget);
  });

  testWidgets('sheet save is disabled without a callback', (tester) async {
    var cancelled = false;
    await pumpThemed(
      tester,
      SizedBox(
        height: 200,
        child: SheetScaffold(
          title: 'Log',
          onCancel: () => cancelled = true,
          onSave: null,
          child: const SizedBox(),
        ),
      ),
    );
    await tester.tap(find.text('Cancel'));
    expect(cancelled, isTrue);
    expect(
      tester.getSemantics(find.text('Save')),
      matchesSemantics(
        isButton: true,
        hasEnabledState: true,
        isEnabled: false,
        label: 'Save',
      ),
    );
  });

  testWidgets('day pager disables next on today', (tester) async {
    var prev = 0;
    await pumpThemed(
      tester,
      DayPager(
        dateLine: '30 November',
        dayName: 'Today',
        onPrevious: () => prev++,
        onNext: null,
      ),
    );
    await tester.tap(find.bySemanticsLabel('Previous day'));
    await tester.tap(find.bySemanticsLabel('Next day'));
    expect(prev, 1);
  });

  testWidgets('moment row and stepper callbacks fire', (tester) async {
    var row = 0, plus = 0, minus = 0;
    await pumpThemed(
      tester,
      Column(
        children: [
          MomentListRow(
            moment: const MomentRow(
              id: 'm1',
              time: '07:35',
              kind: EventKind.meal,
              title: 'Oatmeal',
              subtitle: 'Peaked at 187',
              delta: '+76',
              band: GlucoseBand.high,
            ),
            onTap: () => row++,
          ),
          StepperControl(
            onDecrement: () => minus++,
            onIncrement: () => plus++,
            decrementLabel: 'Less',
            incrementLabel: 'More',
          ),
        ],
      ),
    );
    await tester.tap(find.text('Oatmeal'));
    await tester.tap(find.bySemanticsLabel('More'));
    await tester.tap(find.bySemanticsLabel('Less'));
    expect([row, plus, minus], [1, 1, 1]);
    expect(
      find.bySemanticsLabel('07:35, Oatmeal, Peaked at 187, +76'),
      findsOneWidget,
    );
  });

  testWidgets('reduce motion zeroes durations', (tester) async {
    late SteadyThemeData seen;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: SteadyTheme(
          data: SteadyThemeData.dark(),
          child: Builder(
            builder: (context) {
              seen = context.steady;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    expect(seen.motion.standard, Duration.zero);
  });

  testWidgets('password field hides its text and disables suggestions', (
    tester,
  ) async {
    final controller = TextEditingController(text: 'secret123');
    addTearDown(controller.dispose);
    await pumpThemed(
      tester,
      TextFieldRow(
        placeholder: 'Password',
        semanticLabel: 'Password',
        obscureText: true,
        controller: controller,
      ),
    );
    final field = tester.widget<CupertinoTextField>(
      find.byType(CupertinoTextField),
    );
    expect(field.obscureText, isTrue);
    expect(field.autocorrect, isFalse);
    expect(field.enableSuggestions, isFalse);
    final editable = tester.widget<EditableText>(find.byType(EditableText));
    expect(editable.obscureText, isTrue);
    expect(
      tester.getSemantics(find.byType(EditableText)),
      isSemantics(isObscured: true, isTextField: true),
    );
  });

  testWidgets('plain text field shows its text', (tester) async {
    final controller = TextEditingController(text: 'Oatmeal');
    addTearDown(controller.dispose);
    await pumpThemed(
      tester,
      TextFieldRow(
        placeholder: 'Meal',
        semanticLabel: 'Meal',
        controller: controller,
      ),
    );
    final field = tester.widget<CupertinoTextField>(
      find.byType(CupertinoTextField),
    );
    expect(field.obscureText, isFalse);
    expect(field.autocorrect, isTrue);
  });
}
