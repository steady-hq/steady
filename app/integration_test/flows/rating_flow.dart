import 'package:flutter_test/flutter_test.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_features/steady_features.dart';

import 'e2e_dependencies.dart';
import 'flow_helpers.dart';

/// Someone who has used Steady on most days for two weeks shares a report
/// from Insights: a moment later the system rating prompt is requested,
/// once. Leaving Insights afterwards asks nothing more, as the version
/// was already asked in. A quick glance at Insights right after opening
/// asks nothing either.
///
/// Shared by `test/e2e/` and `integration_test/`.
Future<void> askRegularsForRating(WidgetTester tester) async {
  final clock = FakeClock(e2eNow);
  final now = clock();
  const id = SourceId('sensor');
  final sensor = FakeGlucoseSource(
    id: id,
    readings: [
      // A steady in-range day, every 5 minutes for the last two weeks.
      for (var m = 0; m < 14 * 24 * 60; m += 5)
        GlucoseReading(
          time: now.subtract(Duration(minutes: m)),
          mgdl: 110,
          source: id,
        ),
    ],
  );
  // Started 20 days ago; the days themselves come from the readings.
  final store = InMemoryRatingStore(
    RatingRecord(firstSeen: now.subtract(const Duration(days: 20))).encode(),
  );
  final asker = FakeReviewAsker();
  final deps = e2eDependencies(
    clock: clock,
    settings: const AppSettings(
      activeSource: id,
      disclaimerAccepted: true,
      onboardingComplete: true,
    ),
    extraSources: [
      SourceOption(
        source: sensor,
        name: 'Sensor',
        description: 'Direct connection, as a test stand-in.',
      ),
    ],
    ratingStore: store,
    reviewAsker: asker,
  );
  await startApp(tester, deps);

  // Just opened: a look at Insights and back asks nothing.
  await tester.tap(find.text('Insights'));
  await tester.pumpAndSettle();
  clock.advance(const Duration(seconds: 6));
  await tester.tap(find.text('Home'));
  await tester.pumpAndSettle();
  expect(asker.asks, 0);

  // Every day with the sensor's readings counts, opened or not.
  final standing = await deps.rating.moments.standing();
  expect(standing.activeDays, 14);
  expect(standing.qualified, isTrue);

  // A minute later, a finished share is the moment.
  clock.advance(const Duration(minutes: 1));
  await tester.tap(find.text('Insights'));
  await tester.pumpAndSettle();
  await tapKey(tester, 'insights.share');
  await tapKey(tester, 'share.confirm');
  for (var i = 0; i < 200 && asker.asks == 0; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpAndSettle();
  expect(asker.asks, 1);

  // Once per version: leaving Insights later asks nothing more.
  clock.advance(const Duration(minutes: 1));
  await tester.tap(find.text('Home'));
  await tester.pumpAndSettle();
  expect(asker.asks, 1);
  expect((await deps.rating.moments.record()).asks, hasLength(1));
  await endApp(tester);
}
