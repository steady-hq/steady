import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steady_core/steady_core.dart';

import 'e2e_dependencies.dart';
import 'flow_helpers.dart';

/// An onboarded person with sample data opens Insights on this week so
/// far, steps back a week, switches to 90 days, opens a week from the
/// week-by-week bars and opens a "What is this?" sheet.
Future<void> browseInsights(WidgetTester tester) async {
  final deps = e2eDependencies(
    settings: const AppSettings(
      activeSource: SourceId.demo,
      disclaimerAccepted: true,
      onboardingComplete: true,
    ),
  );
  await startApp(tester, deps);
  await tester.tap(find.text('Insights'));
  await tester.pumpAndSettle();

  // This week so far, against last week.
  expect(find.byKey(const Key('insights.period')), findsOneWidget);
  expect(find.text('This week'), findsOneWidget);
  expect(find.text('30 NOV TO TODAY'), findsOneWidget);
  expect(find.textContaining('from last week ('), findsOneWidget);
  expect(find.text('in range 70 to 180 mg/dL'), findsOneWidget);
  expect(find.byKey(const Key('insights.early')), findsNothing);
  expect(find.textContaining('was '), findsWidgets);

  // One week back: a whole week, compared with the one before it.
  await tester.tap(find.bySemanticsLabel('Previous week'));
  await tester.pumpAndSettle();
  expect(find.text('Last week'), findsOneWidget);
  expect(find.text('23 NOV TO 29 NOV'), findsOneWidget);
  // On a phone-sized screen the daily pattern sits below the fold.
  final agp = find.byKey(const Key('insights.agp'));
  await reveal(tester, agp);
  expect(agp, findsOneWidget);
  await reveal(tester, find.bySemanticsLabel('Next week'));
  await tester.tap(find.bySemanticsLabel('Next week'));
  await tester.pumpAndSettle();
  expect(find.text('This week'), findsOneWidget);

  // 90 days shows the weeks; tapping one opens that week.
  await reveal(tester, find.text('90 days'));
  await tester.tap(find.text('90 days'));
  await tester.pumpAndSettle();
  expect(find.text('Last 90 days'), findsOneWidget);
  // Two weeks of data over 90 days is an early estimate.
  expect(find.byKey(const Key('insights.early')), findsOneWidget);
  final week = find.byKey(const Key('insights.week.11'));
  await reveal(tester, week);
  await tester.tap(week);
  await tester.pumpAndSettle();
  expect(find.text('Last week'), findsOneWidget);
  expect(find.byKey(const Key('insights.weeks')), findsNothing);

  final gmi = find.byKey(const Key('insights.metric.gmi'));
  await reveal(tester, gmi);
  await tapKey(tester, 'insights.metric.gmi');
  expect(find.byKey(const Key('insights.info')), findsOneWidget);
  expect(find.textContaining('not a lab test'), findsOneWidget);
  await tapKey(tester, 'insights.info.done');
  expect(find.byKey(const Key('insights.info')), findsNothing);
  await endApp(tester);
}

/// An onboarded person with sample data types a name for reports in
/// Settings, then on Insights shares the report: the sheet starts on the
/// last 14 days and shows the name. Then they step back a week and share
/// that week instead.
Future<void> shareGlucoseReport(WidgetTester tester) async {
  final sharer = RecordingSharer();
  final deps = e2eDependencies(
    settings: const AppSettings(
      activeSource: SourceId.demo,
      disclaimerAccepted: true,
      onboardingComplete: true,
    ),
    sharer: sharer,
  );
  await startApp(tester, deps);

  await tester.tap(find.text('Settings'));
  await tester.pumpAndSettle();
  final name = find.byKey(const Key('settings.reportName'));
  await reveal(tester, name);
  await tester.enterText(
    find.descendant(of: name, matching: find.byType(EditableText)),
    'Sam Example',
  );
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
  expect((await deps.settings.read()).reportName, 'Sam Example');

  await tester.tap(find.text('Insights'));
  await tester.pumpAndSettle();

  // Cancel shares nothing.
  await tapKey(tester, 'insights.share');
  expect(find.byKey(const Key('share.sheet')), findsOneWidget);
  await tapKey(tester, 'share.cancel');
  expect(find.byKey(const Key('share.sheet')), findsNothing);
  expect(sharer.shared, isEmpty);

  // The last 14 days by default, with the name from Settings.
  await tapKey(tester, 'insights.share');
  expect(find.text('LAST 14 DAYS'), findsOneWidget);
  expect(find.text('17 Nov to today'), findsWidgets);
  expect(find.text('Sam Example'), findsOneWidget);
  await tapKey(tester, 'share.confirm');
  await _until(tester, () => sharer.shared.isNotEmpty);
  final first = sharer.shared.single;
  expect(first.fileName, 'steady-report-2026-11-17-14d.pdf');
  expect(first.subject, startsWith('Steady glucose report, '));
  expect(String.fromCharCodes(first.bytes.take(5)), '%PDF-');
  expect(find.byKey(const Key('insights.shareError')), findsNothing);

  // Last week, as Insights shows it.
  await tester.tap(find.bySemanticsLabel('Previous week'));
  await tester.pumpAndSettle();
  await tapKey(tester, 'insights.share');
  await tapKey(tester, 'share.option.onScreen');
  expect(find.text('LAST WEEK'), findsOneWidget);
  await tapKey(tester, 'share.confirm');
  await _until(tester, () => sharer.shared.length == 2);
  expect(sharer.shared.last.fileName, 'steady-report-2026-11-23-7d.pdf');
  await endApp(tester);
}

/// Lets real async work (font loading, PDF layout) finish until [done].
Future<void> _until(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}
