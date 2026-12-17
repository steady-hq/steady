import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:source_demo/source_demo.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady/app/dependencies.dart';

import 'e2e_dependencies.dart';
import 'flow_helpers.dart';

/// The Home Screen and Lock Screen widgets show what Home shows: the same
/// value, unit and age, a fresh snapshot when a new reading arrives, and
/// the person's unit after they change it in Settings.
Future<void> widgetsFollowHome(WidgetTester tester) async {
  final clock = FakeClock(e2eNow);
  final widgets = RecordingGlancePublisher();
  final deps = e2eDependencies(
    clock: clock,
    glance: widgets,
    settings: const AppSettings(
      activeSource: SourceId.demo,
      disclaimerAccepted: true,
      onboardingComplete: true,
    ),
  );
  await startApp(tester, deps);
  await tester.runAsync(() => deps.glanceFeed.idle);
  await tester.pumpAndSettle();

  // History is synced: the widgets get the value Home shows, its age and
  // the curve of the last hours.
  final first = widgets.published.last;
  final readout = find.byKey(const Key('today.readout'));
  expect(
    find.descendant(of: readout, matching: find.text(first.valueText)),
    findsOneWidget,
  );
  expect(first.unitLabel, 'mg/dL');
  expect(first.moments.first.ageText, '1 min ago');
  expect(find.textContaining('Sample data · 1 min ago'), findsOneWidget);
  expect(first.isStale, isFalse);
  expect(first.last3Hours, isNotEmpty);
  expect(first.last12Hours.length, greaterThan(first.last3Hours.length));
  // The watch's Today page and its sentence for the last 3 hours: the
  // share in range and the average are the ones Home shows for today.
  final today = first.today!;
  final metrics = find.byKey(const Key('today.metrics'), skipOffstage: false);
  for (final figure in [
    today.inRangeText.replaceAll('%', ''),
    today.averageText,
  ]) {
    expect(
      find.descendant(
        of: metrics,
        matching: find.textContaining(figure, skipOffstage: false),
        skipOffstage: false,
      ),
      findsWidgets,
      reason: figure,
    );
  }
  expect(first.rangeText, contains('your range of 70–180'));
  expect(first.recentText, isNotEmpty);
  // The words move on by themselves until the next snapshot.
  expect(first.moments.last.ageText, startsWith('Last updated'));

  // A live reading arrives: the widgets get it.
  clock.advance(const Duration(minutes: 3));
  final demo = deps.catalog.byId(SourceId.demo)!.source as DemoGlucoseSource;
  final live = demo.tick()!;
  await tester.pumpAndSettle();
  await tester.runAsync(() => deps.glanceFeed.idle);
  final second = widgets.published.last;
  expect(second.readingTime, live.time);
  expect(second.valueText, GlucoseUnit.mgdl.format(live.mgdl));
  expect(second.moments.first.ageText, 'just now');

  // Switching units in Settings redraws the widgets in mmol/L.
  await tapKey(tester, 'tab.settings');
  await tester.tap(find.text('mmol/L'));
  await tester.pumpAndSettle();
  await tester.runAsync(() => deps.glanceFeed.idle);
  final third = widgets.published.last;
  expect(third.unitLabel, 'mmol/L');
  expect(third.valueText, GlucoseUnit.mmol.format(live.mgdl));

  await tapKey(tester, 'tab.home');
  expect(
    find.descendant(of: readout, matching: find.text(third.valueText)),
    findsOneWidget,
  );
  await endApp(tester);
}

/// With Steady closed, a wake-up from the phone (new glucose in the
/// health store) syncs and gives the widgets the newest reading, with no
/// screen involved.
Future<void> widgetsUpdateInBackground(WidgetTester tester) async {
  final clock = FakeClock(e2eNow);
  final widgets = RecordingGlancePublisher();
  final deps = e2eDependencies(
    clock: clock,
    glance: widgets,
    settings: const AppSettings(
      activeSource: SourceId.demo,
      disclaimerAccepted: true,
      onboardingComplete: true,
    ),
  );

  await tester.runAsync(deps.refreshWidgets);
  final first = widgets.published.last;
  expect(first.isStale, isFalse);
  expect(
    clock().difference(first.readingTime!).inMinutes,
    lessThanOrEqualTo(5),
  );

  // An hour later the sensor's app has saved more readings: the next
  // wake-up brings the widgets up to date again.
  clock.advance(const Duration(hours: 1));
  await tester.runAsync(deps.refreshWidgets);
  final second = widgets.published.last;
  expect(second.readingTime!.isAfter(first.readingTime!), isTrue);
  expect(
    clock().difference(second.readingTime!).inMinutes,
    lessThanOrEqualTo(5),
  );
  expect(second.isStale, isFalse);
  await tester.runAsync(deps.dispose);
}

/// The live reading on the Lock Screen: off until turned on in Settings,
/// then it shows what Home shows; it ends when turned off, and comes back
/// each time Steady comes to the front while it is on (iOS ends it eight
/// hours after it starts). New readings reach it through the widgets'
/// snapshot, so background wake-ups keep it fresh too.
Future<void> liveReadingFollowsSettings(WidgetTester tester) async {
  final clock = FakeClock(e2eNow);
  final widgets = RecordingGlancePublisher();
  final live = RecordingLiveActivityHost();
  final deps = e2eDependencies(
    clock: clock,
    glance: widgets,
    liveActivity: live,
    settings: const AppSettings(
      activeSource: SourceId.demo,
      disclaimerAccepted: true,
      onboardingComplete: true,
    ),
  );
  await startApp(tester, deps);
  await tester.runAsync(() => deps.glanceFeed.idle);
  await tester.pumpAndSettle();
  expect(live.calls, isEmpty);

  // Turned on in Settings: it shows the value Home shows.
  await tapKey(tester, 'tab.settings');
  expect(find.text('Live reading'), findsOneWidget);
  await tapKey(tester, 'settings.liveActivity');
  await tester.runAsync(() => deps.liveActivity.idle);
  await tester.pumpAndSettle();
  final shown = live.showing!;
  expect(live.calls, ['show ${shown.valueText}']);
  await tapKey(tester, 'tab.home');
  final readout = find.byKey(const Key('today.readout'));
  expect(
    find.descendant(of: readout, matching: find.text(shown.valueText)),
    findsOneWidget,
  );

  // A new reading arrives: it goes out with the widgets' snapshot, which
  // also updates the running view (in front, or during a background
  // wake-up, see widgetsUpdateInBackground).
  clock.advance(const Duration(minutes: 3));
  final demo = deps.catalog.byId(SourceId.demo)!.source as DemoGlucoseSource;
  final reading = demo.tick()!;
  await tester.pumpAndSettle();
  await tester.runAsync(() => deps.glanceFeed.idle);
  expect(widgets.published.last.readingTime, reading.time);

  // Back in front hours later: it is shown again with the newest reading.
  clock.advance(const Duration(hours: 9));
  final later = demo.tick()!;
  await resume(tester, deps);
  expect(live.calls, hasLength(2));
  expect(live.showing!.readingTime, later.time);

  // Turned off: it ends, and stays off when Steady comes back.
  await tapKey(tester, 'tab.settings');
  await tapKey(tester, 'settings.liveActivity');
  await tester.runAsync(() => deps.liveActivity.idle);
  await tester.pumpAndSettle();
  expect(live.calls.last, 'end');
  await resume(tester, deps);
  expect(live.calls.last, 'end');
  expect(live.calls, hasLength(3));
  await endApp(tester);
}

/// Brings the app back to the front, as after the phone was unlocked.
Future<void> resume(WidgetTester tester, AppDependencies deps) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpAndSettle();
  await tester.runAsync(() => deps.liveActivity.idle);
  await tester.pumpAndSettle();
}
