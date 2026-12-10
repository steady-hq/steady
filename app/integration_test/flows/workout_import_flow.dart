import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:source_health/source_health.dart';
import 'package:source_health/testing.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_ui/steady_ui.dart'
    show EventKind, GlucoseChart, SheetScaffold;

import 'e2e_dependencies.dart';
import 'flow_helpers.dart';

/// Workout import, shared by headless and device e2e. The health store is
/// a fake gateway behind the real `HealthWorkoutSource`, so it runs the
/// same on a device without Health permissions.

const _onboarded = AppSettings(
  activeSource: SourceId.demo,
  disclaimerAccepted: true,
  onboardingComplete: true,
);

/// A morning run recorded by a watch and, a little shorter, by a phone
/// app: one session that must show up once.
FakeHealthGateway workoutGateway() {
  HealthActivityRecord run(String id, int startMin, int endMin, String app) =>
      HealthActivityRecord(
        id: id,
        kind: ActivitySampleKind.workout,
        start: DateTime(2026, 11, 30, 8, startMin),
        end: DateTime(2026, 11, 30, 8, endMin),
        value: 0,
        sourceId: app,
        workoutType: 'RUNNING',
      );
  return FakeHealthGateway(
    activity: [
      run('w-watch', 0, 35, 'com.apple.health.watch'),
      run('w-app', 2, 30, 'com.example.runs'),
    ],
  );
}

/// "Choose in Apple Health" in Settings turns on the workout import; the
/// run shows on Home once, like a logged activity, survives a refresh
/// without doubling, and stays deleted after the person deletes it.
Future<void> importWorkoutsFromHealth(WidgetTester tester) async {
  final gateway = workoutGateway();
  final deps = e2eDependencies(
    settings: _onboarded,
    workouts: HealthWorkoutSource(gateway: gateway),
  );
  await startApp(tester, deps);

  // Nothing is imported until the person turns it on.
  expect(find.text('Run', skipOffstage: false), findsNothing);
  await tapKey(tester, 'tab.settings');
  expect(find.text('Workouts'), findsOneWidget);
  await tapKey(tester, 'settings.health.choose');
  expect(gateway.workoutAccessRequests, 1);
  expect(gateway.accessRequests, 0, reason: 'asks for workouts only');

  // Home shows the run once, marked as imported, and on the chart.
  await tapKey(tester, 'tab.home');
  const id = 'workout-w-watch';
  final row = find.byKey(const Key('today.moment.$id'));
  await reveal(tester, row);
  expect(find.descendant(of: row, matching: find.text('Run')), findsOne);
  expect(
    find.descendant(of: row, matching: find.text('35 min · Imported')),
    findsOne,
  );
  final chart = tester.widget<GlucoseChart>(
    find.byKey(const Key('today.chart'), skipOffstage: false),
  );
  expect(chart.events.where((e) => e.label == 'Run'), hasLength(1));

  Future<List<LogEntry>> stored() => deps.logs.range(
    e2eNow.subtract(const Duration(days: 1)).toUtc(),
    e2eNow.add(const Duration(days: 1)).toUtc(),
  );

  // Coming back to the app reads again without doubling.
  await deps.refresh();
  await tester.pumpAndSettle();
  expect((await stored()).map((e) => e.id), [id]);

  // Delete it like any entry; it does not come back.
  await tapKey(tester, 'today.moment.$id');
  await tester.scrollUntilVisible(
    find.byKey(const Key('log.delete')),
    200,
    scrollable: find
        .descendant(
          of: find.byType(SheetScaffold),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pumpAndSettle();
  await tapKey(tester, 'log.delete');
  await tapKey(tester, 'log.delete.confirm');
  expect(row, findsNothing);
  await deps.refresh();
  await tester.pumpAndSettle();
  expect(await stored(), isEmpty);
  expect(find.text('Run', skipOffstage: false), findsNothing);
  await endApp(tester);
}

/// "Choose in Apple Health" turns on the sleep import: last night, written
/// as stages with an awake gap, shades the chart as one sleep, shows on
/// Home as one row with the wake-up and the glucose while asleep, and
/// Insights adds the nights with sleep data to its overnight figures.
Future<void> importSleepFromHealth(WidgetTester tester) async {
  HealthActivityRecord stage(String id, DateTime start, int minutes) =>
      HealthActivityRecord(
        id: id,
        kind: ActivitySampleKind.sleep,
        start: start,
        end: start.add(Duration(minutes: minutes)),
        value: minutes.toDouble(),
        sourceId: 'com.apple.health.watch',
      );
  final bed = DateTime(2026, 11, 29, 23, 10);
  final gateway = FakeHealthGateway(
    activity: [
      stage('s1', bed, 200),
      stage('s2', bed.add(const Duration(minutes: 200)), 220),
      // Awake for 5 min, then back to sleep: still the same night.
      stage('s3', bed.add(const Duration(minutes: 425)), 25),
    ],
  );
  final deps = e2eDependencies(
    settings: _onboarded,
    sleep: HealthSleepSource(gateway: gateway),
  );
  await startApp(tester, deps);

  await tapKey(tester, 'tab.settings');
  await tapKey(tester, 'settings.health.choose');
  expect(gateway.sleepAccessRequests, 1);
  expect(gateway.accessRequests, 0, reason: 'asks for sleep only');

  await tapKey(tester, 'tab.home');
  final row = find.byKey(
    Key('today.moment.sleep-${bed.toUtc().millisecondsSinceEpoch}'),
  );
  await reveal(tester, row);
  expect(
    find.descendant(
      of: row,
      matching: find.textContaining(
        '23:10 – 06:40 · 7h 25m asleep · Woke once',
      ),
    ),
    findsOne,
  );
  final chart = tester.widget<GlucoseChart>(
    find.byKey(const Key('today.chart'), skipOffstage: false),
  );
  expect(chart.events.where((e) => e.kind == EventKind.sleep), hasLength(1));

  await tapKey(tester, 'tab.insights');
  final overnight = find.byKey(const Key('insights.overnight'));
  await reveal(tester, overnight);
  expect(
    find.descendant(
      of: overnight,
      matching: find.textContaining('Sleep data for 1 night'),
    ),
    findsOne,
  );
  await endApp(tester);
}

/// "Choose in Apple Health" turns on the steps import: it asks for steps
/// only, Home lists the day's steps with the busiest hour and the steps
/// after a meal, and reading again on resume never counts an hour twice.
Future<void> importStepsFromHealth(WidgetTester tester) async {
  HealthActivityRecord hour(int h, double steps, {int minutes = 60}) =>
      HealthActivityRecord(
        id: 'steps-$h',
        kind: ActivitySampleKind.steps,
        start: DateTime(2026, 11, 30, h),
        end: DateTime(2026, 11, 30, h).add(Duration(minutes: minutes)),
        value: steps,
        sourceId: 'store',
      );
  final gateway = FakeHealthGateway(
    activity: [hour(7, 400), hour(8, 1200), hour(9, 150, minutes: 41)],
  );
  final deps = e2eDependencies(
    settings: _onboarded,
    steps: HealthStepsSource(gateway: gateway),
    logs: [
      MealEntry(
        id: 'breakfast',
        time: DateTime(2026, 11, 30, 7, 30),
        utcOffset: e2eNow.timeZoneOffset,
        title: 'Oatmeal',
      ),
    ],
  );
  await startApp(tester, deps);
  final day = DateTime(2026, 11, 30).toUtc().millisecondsSinceEpoch;
  final row = find.byKey(Key('today.moment.steps-$day'));

  // Nothing is read until the person turns it on.
  expect(
    find.byKey(Key('today.moment.steps-$day'), skipOffstage: false),
    findsNothing,
  );
  await tapKey(tester, 'tab.settings');
  await tapKey(tester, 'settings.health.choose');
  expect(gateway.stepsAccessRequests, 1);
  expect(gateway.accessRequests, 0, reason: 'asks for steps only');

  await tapKey(tester, 'tab.home');
  await reveal(tester, row);
  expect(find.descendant(of: row, matching: find.text('Steps')), findsOne);
  expect(
    find.descendant(
      of: row,
      matching: find.text('1,750 so far · Most from 08:00 to 09:00'),
    ),
    findsOne,
  );
  // Half of the 07:00 hour and all of 08:00 fall in the 90 min after it.
  final meal = find.byKey(const Key('today.moment.breakfast'));
  await reveal(tester, meal);
  expect(
    find.descendant(
      of: meal,
      matching: find.textContaining('1,400 steps after'),
    ),
    findsOne,
  );

  // The running hour grows; reading again replaces it instead of adding.
  gateway.activity
    ..removeLast()
    ..add(hour(9, 450, minutes: 41));
  await deps.refresh();
  await tester.pumpAndSettle();
  await reveal(tester, row);
  expect(
    find.descendant(
      of: row,
      matching: find.text('2,050 so far · Most from 08:00 to 09:00'),
    ),
    findsOne,
  );
  await endApp(tester);
}
