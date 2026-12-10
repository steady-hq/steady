import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady/app/content.dart';

import 'helpers/fakes.dart';
import 'helpers/pump_app.dart';

ImportedWorkout _walk() => ImportedWorkout(
  id: 'w1',
  start: testNow.subtract(const Duration(hours: 2)),
  end: testNow.subtract(const Duration(hours: 1)),
  kind: ActivityKind.walk,
);

/// Settings > From Apple Health: values only, and "Choose in Apple
/// Health", which asks the first time and opens the system settings after.
void main() {
  Future<void> openSettings(
    WidgetTester tester, {
    WorkoutSource? workouts,
    SleepSource? sleep,
    StepsSource? steps,
    UrlOpener? openUrl,
  }) async {
    await useTallSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(
        settings: onboarded,
        workouts: workouts,
        sleep: sleep,
        steps: steps,
        openUrl: openUrl,
        healthAccessUrl: Uri.parse('app-settings:'),
      ),
    );
    await tester.tapKey('tab.settings');
  }

  String value(WidgetTester tester, String key) => tester
      .widgetList<Text>(
        find.descendant(
          of: find.byKey(Key('settings.health.$key')),
          matching: find.byType(Text),
        ),
      )
      .last
      .data!;

  testWidgets('without a health store there is no From Apple Health', (
    tester,
  ) async {
    await openSettings(tester);
    expect(find.byKey(const Key('settings.data')), findsOneWidget);
    expect(find.byKey(const Key('settings.source')), findsOneWidget);
    expect(find.byKey(const Key('settings.health')), findsNothing);
    expect(
      find.text('Steady keeps a year of readings on this phone.'),
      findsOneWidget,
    );
    await tester.unmountApp();
  });

  testWidgets('nothing arrived: None yet, with where to check', (tester) async {
    await openSettings(tester, workouts: FakeWorkoutSource());
    expect(find.text('FROM APPLE HEALTH'), findsOneWidget);
    for (final k in ['glucose', 'sleep', 'workouts', 'steps']) {
      expect(value(tester, k), 'None yet');
    }
    expect(
      find.textContaining(
        'If you expected data here, check that it’s allowed in Apple Health.',
      ),
      findsOneWidget,
    );
    expect(find.byType(CupertinoSwitch), findsNWidgets(1)); // Online reads
    await tester.unmountApp();
  });

  testWidgets('Choose in Apple Health: the first time it asks and reads '
      'every kind, then it opens the settings', (tester) async {
    final opened = <Uri>[];
    final workouts = FakeWorkoutSource(stored: [_walk()]);
    final sleep = FakeSleepSource();
    final steps = FakeStepsSource(
      stored: [
        ActivitySample(
          start: DateTime(testNow.year, testNow.month, testNow.day, 8),
          end: DateTime(testNow.year, testNow.month, testNow.day, 9),
          kind: ActivitySampleKind.steps,
          value: 4210,
        ),
      ],
    );
    await openSettings(
      tester,
      workouts: workouts,
      sleep: sleep,
      steps: steps,
      openUrl: (u) async {
        opened.add(u);
        return true;
      },
    );
    expect(find.text('Choose in Apple Health'), findsOneWidget);

    await tester.tapKey('settings.health.choose');
    expect(workouts.accessRequests, 1);
    expect(sleep.accessRequests, 1);
    expect(steps.accessRequests, 1);
    expect(opened, isEmpty);
    expect(value(tester, 'workouts'), 'Today');
    expect(value(tester, 'steps'), 'Today, 4,210');
    expect(value(tester, 'sleep'), 'None yet');

    await tester.tapKey('settings.health.choose');
    expect(opened, [Uri.parse('app-settings:')]);
    expect(workouts.accessRequests, 1);
    await tester.unmountApp();
  });

  testWidgets('Health Connect wording', (tester) async {
    await openSettings(
      tester,
      workouts: FakeWorkoutSource(name: 'Health Connect'),
    );
    expect(find.text('FROM HEALTH CONNECT'), findsOneWidget);
    expect(find.text('Choose in Health Connect'), findsOneWidget);
    expect(
      find.textContaining(
        'Older readings, and any gaps, come from Health '
        'Connect.',
      ),
      findsOneWidget,
    );
    await tester.unmountApp();
  });
}
