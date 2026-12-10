import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steady_core/steady_core.dart';

import 'e2e_dependencies.dart';
import 'flow_helpers.dart';

/// User flows shared by two runners:
/// * headless e2e in `test/e2e/` (runs under `flutter test`, every CI run)
/// * device e2e in `integration_test/` (real device or emulator)
///
/// A flow pumps the whole app and drives it through finders only, so it
/// behaves the same in both runners.

/// Fresh install: welcome, what the app shows, disclaimer, units, connect
/// sample data, Home.
Future<void> firstRunToHome(WidgetTester tester) async {
  final deps = e2eDependencies();
  await startApp(tester, deps);

  expect(find.text('Steady'), findsWidgets);
  expect(find.byKey(const Key('onboarding.curve')), findsOneWidget);
  await tapKey(tester, 'onboarding.start');
  expect(find.text('What you will see'), findsOneWidget);
  expect(find.text('Short reads when they fit'), findsOneWidget);
  await tapKey(tester, 'onboarding.tour.continue');
  expect(find.text('Before you start'), findsOneWidget);
  expect(find.text('Not a medical device'), findsOneWidget);
  await tapKey(tester, 'onboarding.accept');
  expect(find.text('Glucose units'), findsOneWidget);
  final preview = find.byKey(const Key('onboarding.units.preview'));
  expect(
    find.descendant(of: preview, matching: find.text('112')),
    findsOneWidget,
  );
  await tester.tap(find.text('mmol/L'));
  await tester.pumpAndSettle();
  expect(
    find.descendant(of: preview, matching: find.text('6.2')),
    findsOneWidget,
  );
  expect(find.text('Target range 3.9–10.0 mmol/L'), findsOneWidget);
  await tapKey(tester, 'onboarding.units.continue');
  expect(find.text('Connect a source'), findsOneWidget);

  await tapKey(tester, 'source.demo');
  expect(find.text('Try Steady with sample data'), findsOneWidget);
  await tapKey(tester, 'setup.action');

  // Connecting completes onboarding and lands on Home.
  expect(find.byKey(const Key('tabs')), findsOneWidget);
  expect(find.byKey(const Key('today.readout')), findsOneWidget);
  expect(find.textContaining('· Sample data ·'), findsOneWidget);
  for (final tab in ['home', 'insights', 'settings']) {
    expect(find.byKey(Key('tab.$tab')), findsOneWidget);
  }
  final s = await deps.settings.read();
  expect(s.onboardingComplete, isTrue);
  expect(s.unit, GlucoseUnit.mmol);
  expect(s.activeSource, SourceId.demo);
  expect(
    await deps.readings.raw(e2eNow.subtract(const Duration(days: 1)), e2eNow),
    isNotEmpty,
  );
  await endApp(tester);
}

/// An onboarded person switches units in the Settings tab; Home follows.
Future<void> switchUnits(WidgetTester tester) async {
  final deps = e2eDependencies(
    settings: const AppSettings(
      activeSource: SourceId.demo,
      disclaimerAccepted: true,
      onboardingComplete: true,
    ),
  );
  await startApp(tester, deps);
  await tapKey(tester, 'tab.settings');
  expect(find.text('70–180 mg/dL'), findsOneWidget);
  await tester.tap(find.text('mmol/L'));
  await tester.pumpAndSettle();
  expect(find.text('3.9–10.0 mmol/L'), findsOneWidget);
  expect((await deps.settings.read()).unit, GlucoseUnit.mmol);

  // Settings itself has no back button, before or after a push.
  expect(find.byKey(const Key('page.back')), findsNothing);
  await tapKey(tester, 'settings.range');
  expect(find.textContaining('3.9 to 10.0 mmol/L'), findsWidgets);
  // The tab bar stays while inside Settings.
  expect(find.byKey(const Key('tabs')), findsOneWidget);
  await tapKey(tester, 'page.back');
  expect(find.byKey(const Key('settings.range')), findsOneWidget);
  expect(find.byKey(const Key('page.back')), findsNothing);

  await tapKey(tester, 'tab.home');
  final readout = find.byKey(const Key('today.readout'));
  expect(
    find.descendant(of: readout, matching: find.text('mmol/L')),
    findsOneWidget,
  );
  await endApp(tester);
}

/// With no source connected, Home offers to connect one; connect sample
/// data, check it in diagnostics, and come back to readings on Home.
Future<void> connectDemoSource(WidgetTester tester) async {
  final deps = e2eDependencies(
    settings: const AppSettings(
      disclaimerAccepted: true,
      onboardingComplete: true,
    ),
    // Diagnostics is in test builds only.
    flags: FeatureFlags(profile: BuildProfile.test),
  );
  await startApp(tester, deps);
  expect(find.text('No glucose source'), findsOneWidget);
  await tester.tap(find.text('Connect a source'));
  await tester.pumpAndSettle();
  expect(find.text('Glucose source'), findsOneWidget);
  await tapKey(tester, 'source.demo');
  await tapKey(tester, 'setup.action');
  expect(find.text('Sample data is on'), findsOneWidget);
  await tapKey(tester, 'setup.action');
  expect(find.text('Glucose source'), findsOneWidget);
  await tapKey(tester, 'page.back');
  expect(find.byKey(const Key('settings.source')), findsOneWidget);
  expect(find.text('Sample data · 1 min ago'), findsOneWidget);

  await tapKey(tester, 'settings.diagnostics');
  expect(find.text('Diagnostics'), findsOneWidget);
  expect(find.text('Sample data'), findsWidgets);
  expect(find.text('288'), findsOneWidget); // 24 h of 5-min history
  expect(find.text('Connected'), findsOneWidget);

  await tapKey(tester, 'tab.home');
  expect(find.byKey(const Key('today.readout')), findsOneWidget);
  await endApp(tester);
}

/// Settings > Help: the open-source page lists what the app is built on,
/// and the privacy policy and support pages open in the browser.
Future<void> helpPages(WidgetTester tester) async {
  final opened = <Uri>[];
  final deps = e2eDependencies(
    settings: const AppSettings(
      activeSource: SourceId.demo,
      disclaimerAccepted: true,
      onboardingComplete: true,
    ),
    openUrl: (u) async {
      opened.add(u);
      return true;
    },
  );
  await startApp(tester, deps);
  await tapKey(tester, 'tab.settings');
  await tapKey(tester, 'settings.opensource');
  expect(find.byKey(const Key('opensource.list')), findsOneWidget);
  await tapKey(tester, 'opensource.steady');
  // The first package A to Z, and the text of its license.
  final first = find.byWidgetPredicate(
    (w) =>
        w.key is ValueKey<String> &&
        (w.key! as ValueKey<String>).value.startsWith('opensource.package.'),
  );
  await reveal(tester, first);
  final key = (tester.widget(first.first).key! as ValueKey<String>).value;
  await tapKey(tester, key);
  expect(find.byKey(const Key('opensource.kind')), findsOneWidget);
  expect(find.byKey(const Key('opensource.license.0')), findsOneWidget);
  await tapKey(tester, 'page.back');
  // The Flutter engine's libraries, one level down.
  await reveal(tester, find.byKey(const Key('opensource.engine')));
  await tapKey(tester, 'opensource.engine');
  expect(find.byKey(const Key('opensource.engineList')), findsOneWidget);
  await tapKey(tester, 'page.back');
  await tapKey(tester, 'page.back');
  await tapKey(tester, 'settings.support');
  await tapKey(tester, 'settings.privacy');
  expect(opened.map((u) => u.path), [
    '/steady-hq/steady',
    '/steady/support/',
    '/steady/privacy/',
  ]);
  await endApp(tester);
}
