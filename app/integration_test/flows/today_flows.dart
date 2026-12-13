import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:source_demo/source_demo.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_ui/steady_ui.dart' show GlucoseChart;

import 'e2e_dependencies.dart';
import 'flow_helpers.dart';

const _onboarded = AppSettings(
  activeSource: SourceId.demo,
  disclaimerAccepted: true,
  onboardingComplete: true,
);

GlucoseChart _chart(WidgetTester tester) =>
    tester.widget<GlucoseChart>(find.byKey(const Key('today.chart')));

String _day(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('today.day'))).data!;

/// Home with sample data: the live value arrives, the window changes, and
/// holding a finger on the chart reads earlier values where the current
/// one is, without moving anything on the page.
Future<void> seeLiveValueAndScrubDay(WidgetTester tester) async {
  final clock = FakeClock(e2eNow);
  final deps = e2eDependencies(clock: clock, settings: _onboarded);
  await startApp(tester, deps);

  // History is synced: the newest 5-minute reading is a minute old.
  expect(find.byKey(const Key('today.readout')), findsOneWidget);
  expect(find.textContaining('Sample data · 1 min ago'), findsOneWidget);

  // Three minutes later a live reading arrives and replaces it.
  clock.advance(const Duration(minutes: 3));
  final demo = deps.catalog.byId(SourceId.demo)!.source as DemoGlucoseSource;
  final live = demo.tick()!;
  await tester.pumpAndSettle();
  expect(find.textContaining('Sample data · just now'), findsOneWidget);
  expect(find.text(GlucoseUnit.mgdl.format(live.mgdl)), findsWidgets);

  // Pick the 3-hour window, then press and hold on the chart.
  await tester.tap(find.text('3H'));
  await tester.pumpAndSettle();
  final chart = find.byKey(const Key('today.chart'));
  await tester.ensureVisible(chart);
  await tester.pumpAndSettle();
  final box = tester.getRect(chart);
  final metrics = find.byKey(const Key('today.metrics'), skipOffstage: false);
  final below = tester.getRect(metrics);
  final gesture = await tester.startGesture(
    Offset(box.left + box.width * 0.3, box.center.dy),
  );
  await tester.pump(const Duration(milliseconds: 600));
  await gesture.moveBy(const Offset(40, 0));
  await tester.pump();

  // The reading under the finger stands where the current one was (it may
  // be scrolled out of view), with its time in place of the trend.
  final scrub = find.byKey(const Key('today.scrub'), skipOffstage: false);
  expect(scrub, findsOneWidget);
  expect(
    find.byKey(const Key('today.readout'), skipOffstage: false),
    findsNothing,
  );
  expect(
    find.descendant(
      of: scrub,
      matching: find.textContaining(
        RegExp(r'^0[6-9]:\d\d$'),
        skipOffstage: false,
      ),
    ),
    findsOneWidget,
  );
  expect(
    find.descendant(
      of: scrub,
      matching: find.textContaining('· Today', skipOffstage: false),
    ),
    findsOneWidget,
  );
  // Nothing moved.
  expect(tester.getRect(chart), box);
  expect(tester.getRect(metrics), below);

  await gesture.up();
  await tester.pumpAndSettle();
  expect(
    find.byKey(const Key('today.scrub'), skipOffstage: false),
    findsNothing,
  );
  expect(
    find.byKey(const Key('today.readout'), skipOffstage: false),
    findsOneWidget,
  );
  expect(tester.getRect(chart), box);
  await endApp(tester);
}

/// Earlier days are on the same screen: step or drag the chart back, see
/// that day's numbers and what was logged, zoom out, and return to now.
Future<void> browsePastDaysOnHome(WidgetTester tester) async {
  final dinner = DateTime(2026, 11, 29, 19, 30);
  final deps = e2eDependencies(
    settings: _onboarded,
    logs: [
      MealEntry(
        id: 'pasta',
        time: dinner,
        utcOffset: dinner.timeZoneOffset,
        title: 'Pasta',
      ),
      NoteEntry(
        id: 'n1',
        time: dinner.add(const Duration(hours: 2)),
        utcOffset: dinner.timeZoneOffset,
        note: 'Late meeting, Stress',
      ),
    ],
  );
  await startApp(tester, deps);

  final now = find.byKey(const Key('today.now'), skipOffstage: false);
  await reveal(tester, find.byKey(const Key('today.day')));
  expect(_day(tester), 'TODAY · MON 30 NOV');
  expect(now, findsNothing);
  expect(_chart(tester).window.end, e2eNow.toUtc());
  expect(find.text('Pasta', skipOffstage: false), findsNothing);
  // The day score says how much of the day it rests on: today so far.
  final basis = find.textContaining(
    RegExp(r'of\sreadings'),
    skipOffstage: false,
  );
  expect(
    tester.widget<Text>(basis).textSpan!.toPlainText(),
    'Day score · from 10 h of readings',
  );

  // One day back: yesterday's chart, numbers and log.
  await tapKey(tester, 'today.earlier');
  expect(_day(tester), 'YESTERDAY · SUN 29 NOV');
  expect(now, findsOneWidget);
  // The whole day, midnight to midnight, so what is listed is on the chart.
  expect(_chart(tester).window.start, DateTime(2026, 11, 29).toUtc());
  expect(_chart(tester).window.end, DateTime(2026, 11, 30).toUtc());
  expect(_chart(tester).events.map((e) => e.label), contains('Pasta'));
  // Yesterday's score rests on the whole day of readings.
  expect(
    tester.widget<Text>(basis).textSpan!.toPlainText(),
    'Day score · from 24 h of readings',
  );
  // The line under the day row gives that day's high and low.
  final sentence = find.byKey(const Key('today.sentence'));
  expect(tester.widget<Text>(sentence).data, startsWith('High '));
  // A new entry starts on the day in view.
  await tapKey(tester, 'today.log');
  expect(find.textContaining('Yesterday, 12:00'), findsOneWidget);
  await tester.tap(find.text('Cancel'));
  await tester.pumpAndSettle();
  for (final text in ['Pasta', 'Late meeting, Stress']) {
    await reveal(tester, find.text(text));
    expect(find.text(text), findsOneWidget);
  }
  // The reading at the top is still the current one.
  await reveal(tester, find.byKey(const Key('today.readout')));
  expect(
    find.byKey(const Key('today.readout'), skipOffstage: false),
    findsOneWidget,
  );

  // Dragging the chart to the right goes further back.
  final chart = find.byKey(const Key('today.chart'));
  await reveal(tester, chart);
  await tester.ensureVisible(chart);
  await tester.pumpAndSettle();
  final before = _chart(tester).window.end;
  await tester.drag(chart, const Offset(160, 0));
  await tester.pumpAndSettle();
  expect(_chart(tester).window.end.isBefore(before), isTrue);

  // A week at a time.
  await reveal(tester, find.text('7D'));
  await tester.ensureVisible(find.text('7D'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('7D'));
  await tester.pumpAndSettle();
  expect(_chart(tester).window.duration, const Duration(days: 7));

  // Zooming out this close to now reaches now, so the chart is live again.
  // The numbers under it are now about the whole week: no day score, and
  // no list of one day.
  await reveal(tester, find.byKey(const Key('today.day')));
  expect(_day(tester), 'LAST 7 DAYS');
  expect(now, findsNothing);
  expect(
    find.byKey(const Key('today.score'), skipOffstage: false),
    findsNothing,
  );
  final hint = find.textContaining('Zoom in to a day');
  await reveal(tester, hint);
  expect(hint, findsOneWidget);

  // Back to now from a week further away.
  await reveal(tester, find.byKey(const Key('today.day')));
  await tapKey(tester, 'today.earlier');
  expect(_day(tester), isNot('LAST 7 DAYS'));
  await tapKey(tester, 'today.now');
  expect(_day(tester), 'LAST 7 DAYS');
  expect(now, findsNothing);
  expect(_chart(tester).window.end, e2eNow.toUtc());
  await endApp(tester);
}
