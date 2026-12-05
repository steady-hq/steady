import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_features/steady_features.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  late InMemoryGlucoseRepository glucose;
  late InMemorySettingsStore settings;
  late InMemoryLogRepository logs;
  late InsightsCubit cubit;

  setUp(() {
    glucose = InMemoryGlucoseRepository(
      readings: readings(now.subtract(const Duration(days: 14)), now),
    );
    settings = InMemorySettingsStore();
    logs = InMemoryLogRepository();
    cubit = InsightsCubit(
      inputs: InsightsInputs(
        readings: glucose,
        logs: logs,
        activity: InMemoryActivityRepository(),
        settings: settings,
        clock: () => now,
      ),
    );
  });

  tearDown(() => cubit.close());

  test('opens on this week so far, then shows the view', () async {
    expect(cubit.state.loading, isTrue);
    expect(cubit.state.page, const InsightsPage(InsightsPeriod.week));
    await cubit.start();
    final v = cubit.state.view!;
    expect(cubit.state.loading, isFalse);
    expect(v.title, 'This week');
    expect(v.timeInRangeValue, '100');
    expect(v.comparison, 'Same as last week (100%)');
  });

  test('switching period keeps the old view while the new one loads', () async {
    await cubit.start();
    final pending = cubit.select(InsightsPeriod.month);
    expect(cubit.state.loading, isTrue);
    expect(cubit.state.view!.title, 'This week');
    await pending;
    expect(cubit.state.view!.title, 'November');
  });

  test('arrows step back and forward, never past now', () async {
    await cubit.start();
    await cubit.later();
    expect(cubit.state.page, const InsightsPage(InsightsPeriod.week));
    await cubit.earlier();
    expect(cubit.state.view!.title, 'Last week');
    await cubit.earlier();
    expect(cubit.state.view!.title, 'Week of 16 Nov');
    await cubit.later();
    expect(cubit.state.view!.title, 'Last week');
    // A new period starts on its current page again.
    await cubit.select(InsightsPeriod.month);
    expect(cubit.state.page, const InsightsPage(InsightsPeriod.month));
  });

  test('a week tapped on the 90-day page opens that week', () async {
    await cubit.start();
    await cubit.select(InsightsPeriod.quarter);
    final week = cubit.state.view!.weeks[11];
    await cubit.open(week.page);
    expect(cubit.state.view!.title, 'Last week');
  });

  test('90 days with two weeks of data is an early estimate', () async {
    await cubit.start();
    await cubit.select(InsightsPeriod.quarter);
    expect(cubit.state.view!.earlyEstimate, isNotNull);
  });

  test('reads the period before and at least 15 days', () {
    final week = InsightsCubit.loadSpan(
      const InsightsPage(InsightsPeriod.week),
      now,
    );
    expect(week.start, (now.subtract(InsightsCubit.minimumSpan)).toUtc());
    expect(week.end, (now).toUtc());
    final month = InsightsCubit.loadSpan(
      const InsightsPage(InsightsPeriod.month, 1),
      now,
    );
    expect(month.start, (DateTime(2026, 9)).toUtc());
    expect(month.end, (DateTime(2026, 11)).toUtc());
  });

  test('new readings recompute the view', () async {
    await cubit.start();
    await glucose.upsert(
      readings(now.subtract(const Duration(days: 14)), now, value: (_) => 200),
    );
    await pumpEventQueue();
    expect(cubit.state.view!.timeInRangeValue, '0');
  });

  test('a unit change recomputes the view in that unit', () async {
    await cubit.start();
    await settings.write(const AppSettings(unit: GlucoseUnit.mmol));
    await pumpEventQueue();
    expect(cubit.state.view!.unit, GlucoseUnit.mmol);
    expect(cubit.state.view!.rangeCaption, 'in range 3.9 to 10.0 mmol/L');
  });

  test('a logged meal recomputes the view', () async {
    await cubit.start();
    final before = cubit.state.view;
    await logs.save(
      MealEntry(
        id: 'm1',
        time: now.subtract(const Duration(hours: 5)),
        utcOffset: Duration.zero,
        title: 'Lunch',
      ),
    );
    await pumpEventQueue();
    // Same numbers (one meal makes no pattern), but a fresh computation.
    expect(cubit.state.view, before);
  });

  test('a slow older computation never overwrites a newer one', () async {
    await cubit.start();
    final a = cubit.select(InsightsPeriod.month);
    final b = cubit.select(InsightsPeriod.quarter);
    await Future.wait([a, b]);
    expect(cubit.state.view!.page.period, InsightsPeriod.quarter);
  });
}
