import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_features/steady_features.dart';

import '../../integration_test/flows/e2e_dependencies.dart';
import '../helpers/fakes.dart';
import '../helpers/pump_app.dart';

final class FailingSharer implements ReportSharer {
  @override
  Future<void> share(
    List<int> bytes, {
    required String fileName,
    required String subject,
  }) => Future.error(StateError('no share sheet'));
}

void main() {
  Future<void> openInsights(
    WidgetTester tester, {
    AppSettings settings = onboarded,
    ReportSharer? sharer,
  }) async {
    await usePhoneSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(settings: settings, sharer: sharer),
    );
    await tester.tap(find.text('Insights'));
    await tester.pumpAndSettle();
  }

  testWidgets('opens on this week so far, against last week', (tester) async {
    await openInsights(tester);
    expect(find.text('This week'), findsOneWidget);
    expect(find.text('30 NOV TO TODAY'), findsOneWidget);
    expect(find.byKey(const Key('insights.change')), findsOneWidget);
    expect(find.textContaining('from last week ('), findsOneWidget);
    expect(find.text('in range 70 to 180 mg/dL'), findsOneWidget);
    expect(find.text('AVERAGE'), findsOneWidget);
    expect(find.text('GMI'), findsOneWidget);
    expect(find.text('VARIABILITY'), findsOneWidget);
    expect(find.text('SENSOR DATA'), findsOneWidget);
    expect(find.textContaining('was '), findsNWidgets(4));
    // Weeks never carry the early-estimate line.
    expect(find.byKey(const Key('insights.early')), findsNothing);
    // The legend keeps lows on the left and highs on the right.
    final low = tester.getCenter(find.byKey(const Key('insights.legend.low')));
    final high = tester.getCenter(
      find.byKey(const Key('insights.legend.high')),
    );
    expect(low.dx, lessThan(high.dx));
    await tester.unmountApp();
  });

  testWidgets('arrows step through weeks, never past this one', (tester) async {
    await openInsights(tester);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Next week')),
      isNot(matchesSemantics(isEnabled: true, hasEnabledState: true)),
    );
    await tester.tap(find.bySemanticsLabel('Previous week'));
    await tester.pumpAndSettle();
    expect(find.text('Last week'), findsOneWidget);
    expect(find.text('23 NOV TO 29 NOV'), findsOneWidget);
    expect(find.textContaining('from the week before ('), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Previous week'));
    await tester.pumpAndSettle();
    expect(find.text('Week of 16 Nov'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Next week'));
    await tester.pumpAndSettle();
    expect(find.text('Last week'), findsOneWidget);
    await tester.unmountApp();
  });

  testWidgets('month and 90 days, with the weeks on 90 days', (tester) async {
    await openInsights(tester);
    expect(find.byKey(const Key('insights.weeks')), findsNothing);
    await tester.tap(find.text('Month'));
    await tester.pumpAndSettle();
    expect(find.text('November'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Previous month'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('insights.pager')),
        matching: find.text('October'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('90 days'));
    await tester.pumpAndSettle();
    expect(find.text('Last 90 days'), findsOneWidget);
    expect(find.byKey(const Key('insights.early')), findsOneWidget);
    final weeks = find.byKey(const Key('insights.weeks'));
    await tester.scrollUntilVisible(weeks, 200);
    expect(find.text('Tap a week to open it.'), findsOneWidget);
    final week = find.byKey(const Key('insights.week.10'));
    await tester.ensureVisible(week);
    await tester.pumpAndSettle();
    await tester.tap(week);
    await tester.pumpAndSettle();
    expect(find.text('Week of 16 Nov'), findsOneWidget);
    await tester.unmountApp();
  });

  testWidgets('every number opens its "What is this?" sheet', (tester) async {
    await openInsights(tester);
    for (final (key, title) in [
      ('insights.tir', 'Time in range'),
      ('insights.metric.average', 'Average glucose'),
      ('insights.metric.gmi', 'GMI'),
      ('insights.metric.variability', 'Variability (CV)'),
      ('insights.metric.wear', 'Sensor data'),
    ]) {
      await tester.tapKey(key);
      final sheet = find.byKey(const Key('insights.info'));
      expect(sheet, findsOneWidget, reason: key);
      expect(
        find.descendant(
          of: sheet,
          matching: find.textContaining(title.split(' ').first),
        ),
        findsWidgets,
        reason: key,
      );
      await tester.tapKey('insights.info.done');
      expect(sheet, findsNothing);
    }
    await tester.unmountApp();
  });

  testWidgets('without readings it says so', (tester) async {
    await openInsights(
      tester,
      settings: const AppSettings(
        disclaimerAccepted: true,
        onboardingComplete: true,
      ),
    );
    expect(find.byKey(const Key('insights.empty')), findsOneWidget);
    expect(
      find.text('No sensor readings from 30 Nov to today.'),
      findsOneWidget,
    );
    // Nothing to put in a report yet.
    expect(find.byKey(const Key('insights.share')), findsNothing);
    await tester.unmountApp();
  });

  testWidgets('pattern rows and overnight come from the data', (tester) async {
    await openInsights(tester);
    await tester.tap(find.bySemanticsLabel('Previous week'));
    await tester.pumpAndSettle();
    final overnight = find.byKey(const Key('insights.overnight'));
    await tester.scrollUntilVisible(overnight, 300);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('From 12:00 AM to 6:00 AM, over 7 nights'),
      findsOneWidget,
    );
    await tester.unmountApp();
  });

  group('share report', () {
    testWidgets('starts on the last 14 days, with the name from Settings', (
      tester,
    ) async {
      final sharer = RecordingSharer();
      await openInsights(
        tester,
        settings: onboarded.copyWith(reportName: 'Sam Example'),
        sharer: sharer,
      );
      await tester.tapKey('insights.share');
      expect(find.text('LAST 14 DAYS'), findsOneWidget);
      expect(find.text('Sam Example'), findsOneWidget);
      expect(find.byKey(const Key('share.option.onScreen')), findsOneWidget);
      await tester.tapKey('share.confirm');
      await tester.pumpUntil(() => sharer.shared.isNotEmpty);
      expect(sharer.shared.single.fileName, endsWith('-14d.pdf'));

      // The month on screen instead.
      await tester.tap(find.text('Month'));
      await tester.pumpAndSettle();
      await tester.tapKey('insights.share');
      await tester.tapKey('share.option.onScreen');
      expect(find.text('NOVEMBER'), findsOneWidget);
      await tester.tapKey('share.confirm');
      await tester.pumpUntil(() => sharer.shared.length == 2);
      expect(sharer.shared.last.fileName, 'steady-report-2026-11-01-30d.pdf');
      await tester.unmountApp();
    });

    testWidgets('without a name the sheet says None; Cancel shares nothing', (
      tester,
    ) async {
      final sharer = RecordingSharer();
      await openInsights(tester, sharer: sharer);
      await tester.tapKey('insights.share');
      expect(find.text('None'), findsOneWidget);
      await tester.tapKey('share.cancel');
      expect(find.byKey(const Key('share.sheet')), findsNothing);
      expect(sharer.shared, isEmpty);
      await tester.unmountApp();
    });

    testWidgets('a failed share shows a banner until the period changes', (
      tester,
    ) async {
      await openInsights(tester, sharer: FailingSharer());
      await tester.tapKey('insights.share');
      await tester.tapKey('share.confirm');
      final banner = find.byKey(const Key('insights.shareError'));
      await tester.pumpUntil(() => banner.evaluate().isNotEmpty);
      expect(find.text('The PDF could not be shared.'), findsOneWidget);
      await tester.tap(find.text('Month'));
      await tester.pumpAndSettle();
      expect(banner, findsNothing);
      await tester.unmountApp();
    });
  });
}
