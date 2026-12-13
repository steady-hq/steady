@Tags(['golden'])
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steady/app/dependencies.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';

import '../helpers/fakes.dart';
import '../helpers/pump_app.dart';
import '../helpers/today_fixtures.dart';

/// One golden per Home screen state. The demo source gives a realistic
/// day at the fixed test time; fakes give the states it never reaches.
void main() {
  Future<void> shot(WidgetTester tester, String name) async {
    await expectLater(
      find.byType(CupertinoApp),
      matchesGoldenFile('today/$name.png'),
    );
  }

  Future<AppDependencies> open(
    WidgetTester tester, {
    AppDependencies? deps,
    Brightness brightness = Brightness.dark,
    double textScale = 1,
  }) async {
    await usePhoneSurface(tester);
    final d = deps ?? fakeDependencies(settings: onboarded);
    await tester.pumpSteadyApp(
      dependencies: d,
      brightness: brightness,
      textScale: textScale,
    );
    return d;
  }

  for (final (name, b, scale) in [
    ('ready_dark', Brightness.dark, 1.0),
    ('ready_light', Brightness.light, 1.0),
    ('ready_large', Brightness.dark, 1.6),
  ]) {
    testWidgets(name, (tester) async {
      await open(tester, brightness: b, textScale: scale);
      await shot(tester, name);
      await tester.unmountApp();
    });
  }

  testWidgets('ready with meals, mmol', (tester) async {
    final deps = fakeDependencies(
      settings: onboarded.copyWith(unit: GlucoseUnit.mmol),
    );
    await seedDemoLog(deps);
    await open(tester, deps: deps);
    await shot(tester, 'ready_meals_mmol');
    await tester.unmountApp();
  });

  testWidgets('3 hour window', (tester) async {
    await open(tester);
    await tester.tapText('3H');
    await shot(tester, 'window_3h');
    await tester.unmountApp();
  });

  testWidgets('24 hour window', (tester) async {
    await open(tester);
    await tester.tapText('24H');
    await shot(tester, 'window_24h');
    await tester.unmountApp();
  });

  testWidgets('7 day window', (tester) async {
    await open(tester);
    await tester.tapText('7D');
    await shot(tester, 'window_7d');
    await tester.unmountApp();
  });

  for (final (name, b) in [
    ('past_day', Brightness.dark),
    ('past_day_light', Brightness.light),
  ]) {
    testWidgets(name, (tester) async {
      final deps = fakeDependencies(settings: onboarded);
      await seedDemoLog(deps);
      await open(tester, deps: deps, brightness: b);
      await tester.tapKey('today.earlier');
      // tapKey scrolled the day row into view; show the page from the top.
      await tester.drag(
        find.byKey(const Key('today.chart')),
        const Offset(0, 600),
      );
      await tester.pumpAndSettle();
      await shot(tester, name);
      await tester.unmountApp();
    });
  }

  testWidgets('a night of sleep', (tester) async {
    final deps = fakeDependencies(settings: onboarded);
    // Written as stages with short awake gaps, as Apple Health does: one
    // Sleep row that says how often it was interrupted.
    ActivitySample stage(DateTime start, DateTime end) => ActivitySample(
      start: start,
      end: end,
      kind: ActivitySampleKind.sleep,
      value: end.difference(start).inMinutes.toDouble(),
    );
    await deps.activity.upsert([
      stage(DateTime(2026, 11, 29, 23, 40), DateTime(2026, 11, 30, 2, 10)),
      stage(DateTime(2026, 11, 30, 2, 14), DateTime(2026, 11, 30, 4, 30)),
      stage(DateTime(2026, 11, 30, 4, 31), DateTime(2026, 11, 30, 6, 50)),
    ]);
    await open(tester, deps: deps);
    await shot(tester, 'sleep');
    // The night as one row, with its wake-ups.
    await tester.scrollUntilVisible(
      find.byKey(
        Key(
          'today.moment.sleep-'
          '${DateTime(2026, 11, 29, 23, 40).toUtc().millisecondsSinceEpoch}',
        ),
      ),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await shot(tester, 'sleep_row');
    await tester.unmountApp();
  });

  testWidgets('steps for the day and after a meal', (tester) async {
    final deps = fakeDependencies(settings: onboarded);
    await seedDemoLog(deps);
    ActivitySample hour(int h, double steps, {int minutes = 60}) =>
        ActivitySample(
          start: DateTime(2026, 11, 30, h),
          end: DateTime(2026, 11, 30, h).add(Duration(minutes: minutes)),
          kind: ActivitySampleKind.steps,
          value: steps,
        );
    await deps.activity.upsert([
      hour(7, 640),
      hour(8, 2310),
      hour(9, 180, minutes: 41),
    ]);
    await open(tester, deps: deps);
    await tester.scrollUntilVisible(
      find.byKey(
        Key(
          'today.moment.steps-'
          '${DateTime(2026, 11, 30).toUtc().millisecondsSinceEpoch}',
        ),
      ),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -260));
    await tester.pumpAndSettle();
    await shot(tester, 'steps_row');
    await tester.unmountApp();
  });

  for (final (name, b, dx) in [
    ('scrub_high', Brightness.dark, 250.0),
    ('scrub_in_range_light', Brightness.light, 120.0),
  ]) {
    testWidgets(name, (tester) async {
      await open(tester, brightness: b);
      final chart = tester.getRect(find.byKey(const Key('today.chart')));
      final gesture = await tester.startGesture(
        chart.centerLeft + Offset(dx, 0),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      await shot(tester, name);
      await gesture.up();
      await tester.pumpAndSettle();
      await tester.unmountApp();
    });
  }

  for (final (name, b, scale) in [
    ('lower_dark', Brightness.dark, 1.0),
    ('lower_light', Brightness.light, 1.0),
    ('lower_large', Brightness.dark, 1.6),
  ]) {
    testWidgets(name, (tester) async {
      final deps = fakeDependencies(settings: onboarded);
      await seedDemoLog(deps);
      await open(tester, deps: deps, brightness: b, textScale: scale);
      await tester.drag(
        find.byKey(const Key('today.chart')),
        const Offset(0, -900),
      );
      await tester.pumpAndSettle();
      await shot(tester, name);
      await tester.unmountApp();
    });
  }

  // A day with a gap in the readings: the day score says it rests on the
  // hours that have them.
  testWidgets('score with a gap', (tester) async {
    final day = DateTime(testNow.year, testNow.month, testNow.day);
    await open(
      tester,
      deps: fakeSourceDependencies(
        readings: [
          ...fakeLine(day, day.add(const Duration(hours: 2, minutes: 30))),
          ...fakeLine(
            day.add(const Duration(hours: 6)),
            testNow.subtract(const Duration(minutes: 3)),
          ),
        ],
      ),
    );
    await tester.scrollUntilVisible(
      find.byKey(const Key('today.score')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await shot(tester, 'score_gap');
    await tester.unmountApp();
  });

  testWidgets('stale', (tester) async {
    await open(
      tester,
      deps: fakeSourceDependencies(
        readings: fakeLine(
          testNow.subtract(const Duration(hours: 8)),
          testNow.subtract(const Duration(minutes: 22)),
        ),
      ),
    );
    await shot(tester, 'stale');
    await tester.unmountApp();
  });

  testWidgets('source error', (tester) async {
    final source = FakeGlucoseSource(
      id: fakeSourceId,
      readings: fakeLine(
        testNow.subtract(const Duration(hours: 8)),
        testNow.subtract(const Duration(minutes: 3)),
      ),
    );
    await open(tester, deps: fakeSourceDependencies(source: source));
    source.setStatus(const SourceStatus.error(SourceErrorKind.network));
    await tester.pumpAndSettle();
    await shot(tester, 'source_error');
    await tester.unmountApp();
  });

  testWidgets('no data', (tester) async {
    await open(tester, deps: fakeSourceDependencies(readings: const []));
    await shot(tester, 'no_data');
    await tester.unmountApp();
  });

  testWidgets('no source', (tester) async {
    await open(
      tester,
      deps: fakeDependencies(
        settings: const AppSettings(
          disclaimerAccepted: true,
          onboardingComplete: true,
        ),
      ),
    );
    await shot(tester, 'no_source');
    await tester.unmountApp();
  });
}
