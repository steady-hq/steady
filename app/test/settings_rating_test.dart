import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_features/steady_features.dart';

import '../integration_test/flows/flow_helpers.dart' show reveal;
import 'helpers/fakes.dart';
import 'helpers/pump_app.dart';

void main() {
  Future<FakeReviewAsker> openSettings(
    WidgetTester tester, {
    FeatureFlags? flags,
    RatingStore? store,
  }) async {
    final asker = FakeReviewAsker();
    await useTallSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(
        settings: onboarded,
        reviewAsker: asker,
        ratingStore: store,
        flags: flags,
      ),
    );
    await tester.tapKey('tab.settings');
    return asker;
  }

  testWidgets('Rate Steady opens the App Store review page on iPhone', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final asker = await openSettings(tester);
    await reveal(tester, find.byKey(const Key('settings.rate')));
    expect(find.text(RatingCopy.rateRow), findsOneWidget);
    await tester.tapKey('settings.rate');
    expect(asker.pages, 1);
    expect(asker.asks, 0);
    await tester.unmountApp();
  });

  testWidgets('no Rate Steady row where Steady is in no store', (tester) async {
    await openSettings(tester);
    expect(find.byKey(const Key('settings.rate')), findsNothing);
    await tester.unmountApp();
  });

  testWidgets('store builds have no rating test rows', (tester) async {
    await openSettings(tester);
    expect(find.byKey(const Key('settings.ratingStatus')), findsNothing);
    await tester.unmountApp();
  });

  testWidgets('test builds show progress and can count as a regular', (
    tester,
  ) async {
    final store = InMemoryRatingStore(
      RatingRecord(
        firstSeen: testNow.subtract(const Duration(days: 3)),
        activeDays: [
          dayKey(testNow.subtract(const Duration(days: 1))),
          dayKey(testNow.subtract(const Duration(days: 2))),
        ],
      ).encode(),
    );
    await openSettings(
      tester,
      flags: FeatureFlags(profile: BuildProfile.test),
      store: store,
    );
    final status = find.byKey(const Key('settings.ratingStatus'));
    await reveal(tester, status);
    expect(
      find.descendant(
        of: status,
        matching: find.text('2 of 8 days, under 2 weeks'),
      ),
      findsOneWidget,
    );
    await tester.tapKey('settings.ratingForce');
    expect(
      find.descendant(of: status, matching: find.text('Regular (switch on)')),
      findsOneWidget,
    );
    expect(RatingRecord.decode(store.json).forceQualified, isTrue);
    await tester.unmountApp();
  });
}
