import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:source_health/source_health.dart';
import 'package:source_health/testing.dart';
import 'package:steady/app/dependencies.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_ui/steady_ui.dart' show GlucoseChart;

import 'e2e_dependencies.dart';
import 'flow_helpers.dart';

/// How far back the glucose in [longHistory] goes.
const historyDays = 400;

/// Apple Health, connected, with [historyDays] of glucose and two months
/// in the middle without any.
Future<HealthGlucoseSource> longHistory(FakeClock clock) async {
  const step = Duration(minutes: 30);
  final gateway = FakeHealthGateway()
    ..addSeries(
      start: e2eNow.subtract(const Duration(days: historyDays)),
      step: step,
      count: 200 * 48,
      valueAt: (i) => 105 + 30.0 * ((i % 16) / 16),
    )
    ..addSeries(
      start: e2eNow.subtract(const Duration(days: 140)),
      step: step,
      count: 140 * 48,
      valueAt: (i) => 100 + 40.0 * ((i % 12) / 12),
    );
  final health = HealthGlucoseSource(
    gateway: gateway,
    clock: clock.call,
    store: InMemorySecretStore({HealthGlucoseSource.connectedKey: 'true'}),
  );
  await health.restore();
  return health;
}

/// The app's settings with Apple Health glucose and no other source.
const healthOnly = AppSettings(
  activeSource: SourceId.health,
  disclaimerAccepted: true,
  onboardingComplete: true,
);

/// Lets the history arrive: it comes in pieces with a pause between them.
Future<void> waitForHistory(WidgetTester tester, AppDependencies deps) async {
  final id = HistoryFill.stateId(SourceId.health);
  for (var i = 0; i < 200; i++) {
    if ((await deps.syncState.read(id))?.lastSuccess != null) break;
    await tester.pump(const Duration(milliseconds: 250));
  }
  await tester.pumpAndSettle();
}

/// All of Apple Health's glucose arrives, not only the last two weeks: the
/// first screen is up before it does, then Home and Insights go back to
/// the oldest reading, past a stretch without any.
///
/// Shared by `test/e2e/` and `integration_test/`.
Future<void> wholeHealthHistory(WidgetTester tester) async {
  final clock = FakeClock(e2eNow);
  final health = await longHistory(clock);
  final deps = e2eDependencies(
    clock: clock,
    settings: healthOnly,
    health: health,
  );
  await startApp(tester, deps);
  expect(find.byKey(const Key('today.readout')), findsOneWidget);

  await waitForHistory(tester, deps);
  final oldest = e2eNow.subtract(const Duration(days: historyDays));
  expect(await deps.readings.earliestTime(), oldest.toUtc());

  // Home: a week at a time until it goes no further.
  await tester.tap(find.text('7D'));
  await tester.pumpAndSettle();
  final day = find.byKey(const Key('today.day'), skipOffstage: false);
  String label() => tester.widget<Text>(day).data!;
  await reveal(tester, find.byKey(const Key('today.earlier')));
  for (var i = 0; i < historyDays ~/ 7 + 2; i++) {
    final before = label();
    await tapKey(tester, 'today.earlier');
    if (label() == before) break;
  }
  final chart = find.byKey(const Key('today.chart'), skipOffstage: false);
  final window = tester.widget<GlucoseChart>(chart).window;
  expect(window.start.isAfter(oldest), isFalse, reason: 'the oldest reading');
  expect(window.end.isAfter(oldest), isTrue);

  // Insights: 90 days at a time, on both sides of the empty months.
  await tapKey(tester, 'tab.insights');
  await tester.tap(find.text('90 days'));
  await tester.pumpAndSettle();
  final pager = find.byKey(const Key('insights.pager'));
  for (var i = 0; i < 4; i++) {
    await tester.tap(
      find.descendant(
        of: pager,
        matching: find.bySemanticsLabel(RegExp('^Previous')),
      ),
    );
    await tester.pumpAndSettle();
  }
  expect(find.byKey(const Key('insights.empty')), findsNothing);
  await endApp(tester);
}
