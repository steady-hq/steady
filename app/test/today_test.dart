import 'package:flutter_test/flutter_test.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_ui/steady_ui.dart'
    show
        GlucoseChart,
        GlucoseReadoutView,
        GlowBackdrop,
        ScoreRing,
        SteadyThemeData;
import 'package:cupertino_ui/cupertino_ui.dart' show Color, Key, Offset, Text;

import 'helpers/fakes.dart';
import 'helpers/pump_app.dart';
import 'helpers/today_fixtures.dart';

/// The Home tab against fakes: the demo source at a fixed time, or a fake
/// source for states the demo never reaches.
void main() {
  testWidgets('shows the reading, status, chart and metrics', (tester) async {
    await usePhoneSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(settings: onboarded),
    );
    expect(find.byKey(const Key('today.readout')), findsOneWidget);
    expect(find.text('In range · Sample data · 1 min ago'), findsOneWidget);
    expect(find.byKey(const Key('today.chart')), findsOneWidget);
    expect(find.text('IN RANGE'), findsOneWidget);
    expect(find.text('Rise, nothing logged'), findsOneWidget);
    expect(find.byKey(const Key('today.score')), findsOneWidget);
    expect(
      find.textContaining(RegExp(r'^Day score · from \d+ h of readings$')),
      findsOneWidget,
    );
    expect(find.textContaining(RegExp('^Time.in.range')), findsOneWidget);
    final chart = tester.widget<GlucoseChart>(find.byType(GlucoseChart));
    expect(chart.window.duration, const Duration(hours: 12));
    expect(chart.series.isEmpty, isFalse);
    expect(chart.labels.summary, startsWith('Glucose, last 12 hours. Now '));
    await tester.unmountApp();
  });

  testWidgets('the window picker changes the chart', (tester) async {
    await usePhoneSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(settings: onboarded),
    );
    await tester.tapText('6H');
    var chart = tester.widget<GlucoseChart>(find.byType(GlucoseChart));
    expect(chart.window.duration, const Duration(hours: 6));
    await tester.tapText('24H');
    chart = tester.widget<GlucoseChart>(find.byType(GlucoseChart));
    expect(chart.window.duration, const Duration(hours: 24));
    await tester.unmountApp();
  });

  testWidgets('the chart can zoom out to a week', (tester) async {
    await usePhoneSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(settings: onboarded),
    );
    await tester.tapText('7D');
    final chart = tester.widget<GlucoseChart>(find.byType(GlucoseChart));
    expect(chart.window.duration, const Duration(days: 7));
    expect(chart.labels.summary, startsWith('Glucose, last 7 days.'));
    // Midnights are labelled with their date.
    expect(chart.labels.tick!(DateTime(2026, 11, 28)), '28 Nov');
    await tester.unmountApp();
  });

  testWidgets('stepping back shows that day and keeps the current reading', (
    tester,
  ) async {
    await useTallSurface(tester);
    final deps = fakeDependencies(settings: onboarded);
    await seedDemoLog(deps);
    await tester.pumpSteadyApp(dependencies: deps);
    String day() =>
        tester.widget<Text>(find.byKey(const Key('today.day'))).data!;
    final reading = tester
        .widget<GlucoseReadoutView>(find.byKey(const Key('today.readout')))
        .readout;
    final dayRow = tester.getRect(find.byKey(const Key('today.day')));

    expect(day(), 'TODAY · MON 30 NOV');
    expect(find.byKey(const Key('today.now')), findsNothing);
    expect(find.bySemanticsLabel('Later day'), findsOneWidget);
    expect(find.text('Oatmeal'), findsOneWidget);
    var chart = tester.widget<GlucoseChart>(find.byType(GlucoseChart));
    expect(chart.now, isNotNull);

    final chartTop = tester.getRect(find.byType(GlucoseChart)).top;
    await tester.tapKey('today.earlier');
    expect(day(), 'YESTERDAY · SUN 29 NOV');
    // The day's high and low, and the chart has not moved down or up.
    expect(
      tester.widget<Text>(find.byKey(const Key('today.sentence'))).data,
      startsWith('High '),
    );
    expect(tester.getRect(find.byType(GlucoseChart)).top, chartTop);
    expect(find.text('Oatmeal'), findsNothing);
    expect(find.text('Pasta'), findsOneWidget);
    chart = tester.widget<GlucoseChart>(find.byType(GlucoseChart));
    // The whole of yesterday, so what is listed under it is on it.
    expect(chart.window.start, DateTime(2026, 11, 29).toUtc());
    expect(chart.window.end, DateTime(2026, 11, 30).toUtc());
    expect(chart.events.map((e) => e.label), contains('Pasta'));
    // A past window has no "now" dot, and says where it ends.
    expect(chart.now, isNull);
    expect(chart.labels.summary, startsWith('Glucose, Yesterday.'));
    // The reading stays, and the row under the chart has not moved.
    expect(
      tester
          .widget<GlucoseReadoutView>(find.byKey(const Key('today.readout')))
          .readout
          .value,
      reading.value,
    );
    expect(tester.getRect(find.byKey(const Key('today.day'))).top, dayRow.top);

    await tester.tapKey('today.earlier');
    expect(day(), 'SAT 28 NOV');
    await tester.tapKey('today.later');
    expect(day(), 'YESTERDAY · SUN 29 NOV');
    await tester.tapKey('today.now');
    expect(day(), 'TODAY · MON 30 NOV');
    expect(find.byKey(const Key('today.now')), findsNothing);
    expect(find.text('Oatmeal'), findsOneWidget);
    await tester.unmountApp();
  });

  testWidgets('dragging the chart moves through time', (tester) async {
    await useTallSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(settings: onboarded),
    );
    final chart = find.byKey(const Key('today.chart'));
    await tester.drag(chart, const Offset(200, 0));
    await tester.pumpAndSettle();
    final moved = tester.widget<GlucoseChart>(chart).window.end;
    expect(moved.isBefore(testNow), isTrue);
    expect(find.byKey(const Key('today.now')), findsOneWidget);
    // Dragging forward stops at now.
    await tester.drag(chart, const Offset(-340, 0));
    await tester.pumpAndSettle();
    await tester.drag(chart, const Offset(-340, 0));
    await tester.pumpAndSettle();
    expect(tester.widget<GlucoseChart>(chart).window.end, testNow.toUtc());
    expect(find.byKey(const Key('today.now')), findsNothing);
    await tester.unmountApp();
  });

  testWidgets('holding the chart shows that reading where the current one is', (
    tester,
  ) async {
    await useTallSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(settings: onboarded),
    );
    final chart = find.byKey(const Key('today.chart'));
    final readout = find.byKey(const Key('today.readout'));
    final at = tester.getRect(readout);
    final chartAt = tester.getRect(chart);
    final gesture = await tester.startGesture(
      chartAt.centerLeft + const Offset(120, 0),
    );
    await tester.pump(const Duration(milliseconds: 400));
    final scrub = find.byKey(const Key('today.scrub'));
    expect(scrub, findsOneWidget);
    expect(readout, findsNothing);
    expect(tester.getRect(scrub), at);
    expect(tester.getRect(chart), chartAt);
    final shown = tester.widget<GlucoseReadoutView>(scrub);
    expect(shown.showTrend, isFalse);
    expect(shown.readout.trendLabel, matches(RegExp(r'^\d\d:\d\d$')));
    expect(shown.status!.name, endsWith('· Today'));

    await gesture.up();
    await tester.pumpAndSettle();
    expect(scrub, findsNothing);
    expect(tester.getRect(readout), at);
    await tester.unmountApp();
  });

  testWidgets('the glow follows the reading and the score has a ring', (
    tester,
  ) async {
    await useTallSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(settings: onboarded),
    );
    Color glow() =>
        tester.widget<GlowBackdrop>(find.byType(GlowBackdrop)).color;
    final colors = SteadyThemeData.dark().colors;
    expect(glow(), colors.inRangeAccent);
    final ring = tester.widget<ScoreRing>(find.byType(ScoreRing));
    expect(ring.value, inInclusiveRange(0, 1));
    await tester.unmountApp();

    // No fresh reading: the neutral wash every other page has.
    await tester.pumpSteadyApp(
      dependencies: fakeSourceDependencies(
        readings: fakeLine(
          testNow.subtract(const Duration(hours: 2)),
          testNow.subtract(const Duration(minutes: 30)),
        ),
      ),
    );
    expect(glow(), colors.glucoseInRange);
    await tester.unmountApp();
  });

  testWidgets('logged meals show on the chart and in the list', (tester) async {
    await usePhoneSurface(tester);
    final deps = fakeDependencies(
      settings: onboarded.copyWith(unit: GlucoseUnit.mmol),
    );
    await seedDemoLog(deps);
    await tester.pumpSteadyApp(dependencies: deps);
    expect(find.text('Oatmeal'), findsOneWidget);
    expect(find.text('Walk'), findsOneWidget);
    expect(find.text('Rise, nothing logged'), findsNothing);
    final chart = tester.widget<GlucoseChart>(find.byType(GlucoseChart));
    expect(chart.events.map((e) => e.label), ['Oatmeal', 'Walk']);
    expect(chart.spikes, hasLength(1));
    expect(find.text('mmol/L'), findsOneWidget);
    await tester.unmountApp();
  });

  testWidgets('a stale source dims the reading', (tester) async {
    await usePhoneSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: fakeSourceDependencies(
        readings: fakeLine(
          testNow.subtract(const Duration(hours: 2)),
          testNow.subtract(const Duration(minutes: 30)),
        ),
      ),
    );
    expect(find.textContaining('Last updated'), findsOneWidget);
    expect(find.text('No trend'), findsOneWidget);
    // The day's high and low stay, so the chart keeps its place.
    expect(find.byKey(const Key('today.sentence')), findsOneWidget);
    await tester.unmountApp();
  });

  testWidgets('no readings yet', (tester) async {
    await usePhoneSurface(tester);
    await tester.pumpSteadyApp(dependencies: fakeSourceDependencies());
    expect(find.text('No readings yet'), findsOneWidget);
    expect(find.text('Apple Health · Connected'), findsOneWidget);
    await tester.unmountApp();
  });

  testWidgets('a source error replaces the reading age', (tester) async {
    await usePhoneSurface(tester);
    final source = FakeGlucoseSource(
      id: fakeSourceId,
      readings: fakeLine(
        testNow.subtract(const Duration(hours: 2)),
        testNow.subtract(const Duration(minutes: 2)),
      ),
    );
    await tester.pumpSteadyApp(
      dependencies: fakeSourceDependencies(source: source),
    );
    source.setStatus(const SourceStatus.error(SourceErrorKind.network));
    await tester.pumpAndSettle();
    expect(find.textContaining('Apple Health · No connection'), findsOneWidget);
    await tester.unmountApp();
  });

  testWidgets('with no source, offers to connect one', (tester) async {
    await usePhoneSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(
        settings: const AppSettings(
          disclaimerAccepted: true,
          onboardingComplete: true,
        ),
      ),
    );
    expect(find.text('No glucose source'), findsOneWidget);
    expect(find.byKey(const Key('today.log')), findsNothing);
    await tester.tapText('Connect a source');
    expect(find.text('Glucose source'), findsOneWidget);
    await tester.unmountApp();
  });

  testWidgets('+ opens the log sheet, a meal row opens its entry', (
    tester,
  ) async {
    await usePhoneSurface(tester);
    final deps = fakeDependencies(settings: onboarded);
    await seedDemoLog(deps);
    await tester.pumpSteadyApp(dependencies: deps);
    await tester.tapKey('today.log');
    expect(find.byKey(const Key('log.kind')), findsOneWidget);
    await tester.unmountApp();

    await tester.pumpSteadyApp(dependencies: deps);
    await tester.tapKey('today.moment.breakfast');
    expect(find.byKey(const Key('log.title')), findsOneWidget);
    expect(find.text('Oatmeal'), findsWidgets);
    await tester.unmountApp();
  });

  testWidgets('a rise nothing explains is logged at the time it began', (
    tester,
  ) async {
    await useTallSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(settings: onboarded),
    );
    await tester.tap(find.text('Rise, nothing logged').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('log.kind')), findsOneWidget);
    // Not "Now": the sheet opens on the rise.
    expect(find.textContaining('Now, '), findsNothing);
    await tester.unmountApp();
  });

  testWidgets('on a past day, + starts the entry on that day', (tester) async {
    await useTallSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(settings: onboarded),
    );
    await tester.tapKey('today.earlier');
    await tester.tapKey('today.log');
    expect(find.text('Yesterday, 12:00'), findsOneWidget);
    await tester.unmountApp();
  });

  testWidgets('the day row sits above the chart it is about', (tester) async {
    await useTallSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(settings: onboarded),
    );
    final day = tester.getRect(find.byKey(const Key('today.day')));
    final chart = tester.getRect(find.byKey(const Key('today.chart')));
    final metrics = tester.getRect(find.byKey(const Key('today.metrics')));
    expect(day.bottom, lessThan(chart.top));
    expect(chart.bottom, lessThan(metrics.top));
    await tester.unmountApp();
  });

  testWidgets('at 7D the numbers are about the week, with no day score', (
    tester,
  ) async {
    await useTallSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(settings: onboarded),
    );
    await tester.tapText('7D');
    expect(
      tester.widget<Text>(find.byKey(const Key('today.day'))).data,
      'LAST 7 DAYS',
    );
    expect(find.byKey(const Key('today.score')), findsNothing);
    expect(find.text('Zoom in to a day to see what was logged.'), findsOne);
    expect(find.bySemanticsLabel('Earlier week'), findsOneWidget);
    await tester.unmountApp();
  });

  testWidgets('how to move the chart is said until it has been done', (
    tester,
  ) async {
    await useTallSurface(tester);
    final deps = fakeDependencies(settings: onboarded);
    await tester.pumpSteadyApp(dependencies: deps);
    final hint = find.byKey(const Key('today.hint'));
    expect(hint, findsOneWidget);
    final metrics = tester.getRect(find.byKey(const Key('today.metrics')));
    final chart = find.byKey(const Key('today.chart'));
    await tester.drag(chart, const Offset(120, 0));
    await tester.pumpAndSettle();
    await tester.tapKey('today.now');
    expect(hint, findsNothing);
    // Its going away moves nothing.
    expect(tester.getRect(find.byKey(const Key('today.metrics'))), metrics);
    expect((await deps.settings.read()).chartHintSeen, isTrue);
    await tester.unmountApp();

    // And it stays away the next time the app opens.
    await tester.pumpSteadyApp(dependencies: deps);
    expect(hint, findsNothing);
    await tester.unmountApp();
  });

  testWidgets('the day score says how it is worked out', (tester) async {
    await useTallSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(settings: onboarded),
    );
    await tester.tapKey('today.score');
    final sheet = find.byKey(const Key('insights.info'));
    expect(sheet, findsOneWidget);
    expect(
      find.descendant(of: sheet, matching: find.textContaining('0 to 100')),
      findsOneWidget,
    );
    await tester.tapKey('insights.info.done');
    expect(sheet, findsNothing);
    await tester.unmountApp();
  });
}
