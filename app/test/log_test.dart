import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:steady/app/routes.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_ui/steady_ui.dart' show PlainButton;

import 'helpers/fakes.dart';
import 'helpers/pump_app.dart';

/// Widget tests for the log sheet and what Home lists, on fake storage.
void main() {
  final breakfast = DateTime(2026, 11, 30, 8, 10);
  final walk = DateTime(2026, 11, 30, 7);

  List<LogEntry> sample() => [
    MealEntry(
      id: 'm1',
      time: breakfast,
      utcOffset: breakfast.timeZoneOffset,
      title: 'Eggs and toast',
      tags: const ['portion:small'],
    ),
    ActivityEntry(
      id: 'a1',
      time: walk,
      utcOffset: walk.timeZoneOffset,
      kind: ActivityKind.walk,
      duration: const Duration(minutes: 30),
    ),
  ];

  Future<void> openHome(WidgetTester tester, {List<LogEntry>? logs}) async {
    await useTallSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(settings: onboarded, logs: logs ?? []),
    );
  }

  GoRouter router(WidgetTester tester) =>
      GoRouter.of(tester.element(find.byKey(const Key('today.chart'))));

  Finder field(String key) => find.descendant(
    of: find.byKey(Key(key)),
    matching: find.byType(EditableText),
  );

  bool saveEnabled(WidgetTester tester) =>
      tester
          .widget<PlainButton>(
            find.ancestor(
              of: find.text('Save'),
              matching: find.byType(PlainButton),
            ),
          )
          .onPressed !=
      null;

  for (final (brightness, icons) in [
    (Brightness.light, Brightness.dark),
    (Brightness.dark, Brightness.light),
  ]) {
    testWidgets(
      'closing the log sheet gives the status bar its '
      '${icons.name} icons back',
      (tester) async {
        await usePhoneSurface(tester);
        await tester.pumpSteadyApp(
          dependencies: fakeDependencies(settings: onboarded),
          brightness: brightness,
        );
        unawaited(router(tester).push(Routes.logNew));
        await tester.pumpAndSettle();
        // White on the black behind the sheet.
        expect(
          SystemChrome.latestStyle?.statusBarIconBrightness,
          Brightness.light,
        );
        await tester.tapText('Cancel');
        final style = SystemChrome.latestStyle!;
        expect(style.statusBarIconBrightness, icons);
        expect(style.statusBarBrightness, brightness);
        await tester.unmountApp();
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.iOS,
      }),
    );
  }

  testWidgets('Home lists what was logged today, newest first', (tester) async {
    await openHome(tester, logs: sample());
    final meal = find.byKey(const Key('today.moment.m1'));
    final activity = find.byKey(const Key('today.moment.a1'));
    expect(
      find.descendant(of: meal, matching: find.text('Eggs and toast')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: activity, matching: find.text('Walk')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: activity, matching: find.text('30 min')),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(meal).dy,
      lessThan(tester.getTopLeft(activity).dy),
    );
    expect(find.byKey(const Key('today.empty_day')), findsNothing);
    await tester.unmountApp();
  });

  testWidgets('Save is disabled until a meal has a title', (tester) async {
    await openHome(tester);
    await tester.tapKey('today.log');
    expect(saveEnabled(tester), isFalse);
    await tester.enterText(field('log.title'), 'Soup');
    await tester.pumpAndSettle();
    expect(saveEnabled(tester), isTrue);
    await tester.enterText(field('log.title'), '  ');
    await tester.pumpAndSettle();
    expect(saveEnabled(tester), isFalse);
    await tester.unmountApp();
  });

  testWidgets('note tags fill the note text', (tester) async {
    await openHome(tester);
    await tester.tapKey('today.log');
    await tester.tap(find.text('Note'));
    await tester.pumpAndSettle();
    expect(saveEnabled(tester), isFalse);
    await tester.tapKey('log.tag.Stress');
    await tester.tapKey('log.tag.Sleep');
    final text = tester.widget<CupertinoTextField>(
      find.byKey(const Key('log.note')),
    );
    expect(text.controller!.text, 'Stress, Sleep');
    expect(saveEnabled(tester), isTrue);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Stress, Sleep'), findsOneWidget);
    await tester.unmountApp();
  });

  testWidgets('time chip opens a picker', (tester) async {
    await openHome(tester);
    await tester.tapKey('today.log');
    await tester.tapKey('log.time');
    expect(find.byKey(const Key('log.time.picker')), findsOneWidget);
    await tester.tapKey('log.time.done');
    expect(find.byKey(const Key('log.time.picker')), findsNothing);
    expect(find.text('Now, 09:41'), findsOneWidget);
    await tester.unmountApp();
  });

  testWidgets('editing prefills and locks the entry type', (tester) async {
    await openHome(tester, logs: sample());
    await tester.tapKey('today.moment.m1');
    expect(find.text('Edit'), findsOneWidget);
    expect(
      tester.widget<EditableText>(field('log.title')).controller.text,
      'Eggs and toast',
    );
    expect(find.text('08:10'), findsWidgets);
    await tester.tap(find.text('Activity'));
    await tester.pumpAndSettle();
    expect(find.text('What did you eat?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsNothing);
    await tester.unmountApp();
  });

  testWidgets('a deleted entry shows a message', (tester) async {
    await openHome(tester);
    unawaited(router(tester).push<void>(Routes.logEntry('gone')));
    await tester.pumpAndSettle();
    expect(find.text('This entry is no longer here.'), findsOneWidget);
    await tester.unmountApp();
  });

  testWidgets('new-entry route can preselect activity', (tester) async {
    await openHome(tester);
    unawaited(router(tester).push<void>(Routes.logNewOf('activity')));
    await tester.pumpAndSettle();
    expect(find.text('Duration'), findsOneWidget);
    expect(find.text('30 min'), findsOneWidget);
    await tester.unmountApp();
  });
}
