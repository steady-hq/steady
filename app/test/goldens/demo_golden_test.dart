@Tags(['golden'])
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steady/app/dependencies.dart';
import 'package:steady/app/routes.dart';

import '../helpers/pump_app.dart';

/// Demo mode as someone trying the app sees it: the sample curve with its
/// meals and nights of sleep, on Home and Insights.
void main() {
  final now = DateTime(2026, 12, 13, 9, 30);

  Future<void> shot(WidgetTester tester, String name) async {
    await expectLater(
      find.byType(CupertinoApp),
      matchesGoldenFile('demo/$name.png'),
    );
  }

  testWidgets('home with last night', (tester) async {
    await useTallSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: AppDependencies.demo(clock: () => now),
    );
    await shot(tester, 'home_sleep');
    await tester.unmountApp();
  });

  testWidgets('a past day whose night had a wake-up', (tester) async {
    await useTallSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: AppDependencies.demo(clock: () => now),
      brightness: Brightness.light,
    );
    for (var i = 0; i < 4; i++) {
      await tester.tapKey('today.earlier');
    }
    expect(find.textContaining('Woke once'), findsOneWidget);
    await shot(tester, 'past_day_sleep_light');
    await tester.unmountApp();
  });

  testWidgets('insights with sleep overnight', (tester) async {
    await useTallSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: AppDependencies.demo(
        clock: () => now,
        startRoutes: [Routes.insights],
      ),
    );
    expect(find.textContaining('Sleep data for 7 nights'), findsOneWidget);
    await shot(tester, 'insights_sleep');
    await tester.unmountApp();
  });
}
