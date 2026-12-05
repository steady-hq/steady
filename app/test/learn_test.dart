import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:steady/app/content.dart';
import 'package:steady/app/dependencies.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_features/steady_features.dart';
import 'package:steady_ui/steady_ui.dart' show ProgressLine, ReadRow;

import 'helpers/fakes.dart';
import 'helpers/pump_app.dart';

/// Six reads. `s0` is for a person's first days, which is what the sample
/// data shows (its first reading is two weeks old, so it is not), `s1`
/// for a rise after eating, which the sample day has.
List<Snack> _snacks() => [
  for (var i = 0; i < 6; i++)
    Snack(
      id: 's$i',
      title: 'Read title $i',
      body: 'First paragraph $i.\n\nSecond paragraph $i.',
      takeaway: 'Remember $i',
      topics: [i.isEven ? 'food' : 'sleep'],
      triggers: [
        if (i == 0) ReadTrigger.noData,
        if (i == 1) ReadTrigger.afterMealSpike,
      ],
      sources: [SnackSource(label: 'CDC: Page $i', url: 'https://cdc.gov/$i')],
    ),
];

AppDependencies _deps({
  ContentRepository? content,
  ReadProgressStore? reads,
  UrlOpener? openUrl,
}) => fakeDependencies(
  settings: onboarded,
  content: content ?? InMemoryContentRepository(_snacks()),
  reads: reads,
  openUrl: openUrl,
);

Finder get _homeRead => find.byKey(const Key('read.home'));

Future<void> _openLibrary(WidgetTester tester) async {
  await tester.tapKey('tab.settings');
  await tester.tapKey('settings.library');
}

void main() {
  testWidgets('Home offers the read that fits the day, with why', (
    tester,
  ) async {
    await useTallSurface(tester);
    await tester.pumpSteadyApp(dependencies: _deps());
    final row = tester.widget<ReadRow>(_homeRead);
    expect(row.title, 'Read title 1');
    // The label is the read's own topic, so it can never contradict it.
    expect(row.reason, 'Sleep');
    expect(row.body, 'Remember 1');
    expect(row.read, isFalse);
    await tester.unmountApp();
  });

  testWidgets('opening a read marks it, and it stays for the day', (
    tester,
  ) async {
    final deps = _deps();
    await useTallSurface(tester);
    await tester.pumpSteadyApp(dependencies: deps);
    await tester.tapKey('read.home');
    expect(find.text('First paragraph 1.'), findsOneWidget);
    expect(await deps.reads.read(), {'s1': testNow.toUtc()});

    await tester.tapKey('page.back');
    final row = tester.widget<ReadRow>(_homeRead);
    expect(row.title, 'Read title 1');
    expect(row.read, isTrue);
    expect(
      find.bySemanticsLabel(RegExp('Read title 1, Read, Remember 1')),
      findsOneWidget,
    );
    await tester.unmountApp();
  });

  testWidgets('a read opened on an earlier day is not offered again', (
    tester,
  ) async {
    final reads = InMemoryReadProgressStore({
      's1': testNow.subtract(const Duration(days: 1)),
    });
    await useTallSurface(tester);
    await tester.pumpSteadyApp(dependencies: _deps(reads: reads));
    final row = tester.widget<ReadRow>(_homeRead);
    expect(row.title, isNot('Read title 1'));
    // Nothing else fits the day, so it is simply the next unread one.
    expect(row.reason, anyOf('Food', 'Sleep'));
    expect(row.read, isFalse);
    await tester.unmountApp();
  });

  testWidgets('with everything read, Home offers nothing', (tester) async {
    final reads = InMemoryReadProgressStore({
      for (final s in _snacks())
        s.id: testNow.subtract(const Duration(days: 2)),
      for (final g in SteadyGuide.values)
        g.readId: testNow.subtract(const Duration(days: 2)),
    });
    await useTallSurface(tester);
    await tester.pumpSteadyApp(dependencies: _deps(reads: reads));
    expect(find.byKey(const Key('today.metrics')), findsOneWidget);
    expect(_homeRead, findsNothing);
    await tester.tapKey('tab.settings');
    expect(
      find.descendant(
        of: find.byKey(const Key('settings.library')),
        matching: find.text('All 8 read'),
      ),
      findsOneWidget,
    );
    await tester.tapKey('settings.library');
    expect(find.text('All 8 read'), findsOneWidget);
    expect(tester.widget<ProgressLine>(find.byType(ProgressLine)).value, 1);
    await tester.unmountApp();
  });

  testWidgets('Insights offers a read about the summary', (tester) async {
    final snacks = [
      Snack(
        id: 'week',
        title: 'Reading a summary',
        body: 'Body.',
        topics: const ['basics'],
        triggers: const [ReadTrigger.weeklySummary],
      ),
    ];
    await useTallSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: _deps(content: InMemoryContentRepository(snacks)),
    );
    await tester.tapKey('tab.insights');
    final read = tester.widget<ReadRow>(find.byKey(const Key('read.insights')));
    expect(read.title, 'Reading a summary');
    expect(read.reason, 'About your summary');
    await tester.unmountApp();
  });

  testWidgets('the Library lists every read by topic with progress', (
    tester,
  ) async {
    final deps = _deps();
    await useTallSurface(tester);
    await tester.pumpSteadyApp(dependencies: deps);
    await tester.tapKey('tab.settings');
    expect(find.text('READS'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('settings.library')),
        matching: find.text('0 of 8 read'),
      ),
      findsOneWidget,
    );
    await tester.tapKey('settings.library');
    expect(find.text('Library'), findsOneWidget);
    expect(find.text('0 of 8 read'), findsOneWidget);
    expect(find.text('FOOD'), findsOneWidget);
    expect(find.text('SLEEP'), findsOneWidget);
    for (final s in _snacks()) {
      expect(find.byKey(Key('library.snack.${s.id}')), findsOneWidget);
      expect(find.byKey(Key('library.read.${s.id}')), findsNothing);
    }
    expect(find.textContaining('Not medical advice'), findsOneWidget);

    await tester.tapKey('library.snack.s2');
    expect(find.text('Read title 2'), findsWidgets);
    // A read ends with the way to all of them.
    expect(
      find.descendant(
        of: find.byKey(const Key('snack.library')),
        matching: find.text('1 of 8 read'),
      ),
      findsOneWidget,
    );
    await tester.tapKey('page.back');
    expect(find.text('1 of 8 read'), findsOneWidget);
    expect(find.byKey(const Key('library.read.s2')), findsOneWidget);
    expect(find.byKey(const Key('library.read.s3')), findsNothing);
    expect(
      tester.widget<ProgressLine>(find.byType(ProgressLine)).value,
      closeTo(1 / 8, 1e-9),
    );
    expect(find.bySemanticsLabel('1 of 8 read'), findsWidgets);

    // Settings shows the new count on the way back.
    await tester.tapKey('page.back');
    expect(
      find.descendant(
        of: find.byKey(const Key('settings.library')),
        matching: find.text('1 of 8 read'),
      ),
      findsOneWidget,
    );
    await tester.unmountApp();
  });

  testWidgets('the reader shows paragraphs, takeaway and sources', (
    tester,
  ) async {
    await useTallSurface(tester);
    await tester.pumpSteadyApp(dependencies: _deps());
    await _openLibrary(tester);
    await tester.tapKey('library.snack.s2');

    expect(find.text('Read title 2'), findsWidgets);
    expect(find.text('FOOD'), findsOneWidget);
    expect(find.text('First paragraph 2.'), findsOneWidget);
    expect(find.text('Second paragraph 2.'), findsOneWidget);
    expect(find.text('Remember 2'), findsOneWidget);
    expect(find.text('CDC: Page 2'), findsOneWidget);
    expect(find.text('https://cdc.gov/2'), findsOneWidget);
    await tester.unmountApp();
  });

  testWidgets('tapping a source opens its link', (tester) async {
    final opened = <Uri>[];
    await useTallSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: _deps(
        openUrl: (u) async {
          opened.add(u);
          return true;
        },
      ),
    );
    await _openLibrary(tester);
    await tester.tapKey('library.snack.s2');
    await tester.tapKey('snack.link.https://cdc.gov/2');
    expect(opened, [Uri.parse('https://cdc.gov/2')]);
    await tester.unmountApp();
  });

  testWidgets('an unknown read shows an empty state and marks nothing', (
    tester,
  ) async {
    final deps = _deps();
    await useTallSurface(tester);
    await tester.pumpSteadyApp(dependencies: deps);
    final ctx = tester.element(find.byKey(const Key('today.chart')));
    unawaited(GoRouter.of(ctx).push('/read/nope'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('snack.missing')), findsOneWidget);
    expect(await deps.reads.read(), isEmpty);
    await tester.unmountApp();
  });

  testWidgets('with no content there is nothing to offer or count', (
    tester,
  ) async {
    await useTallSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: _deps(content: InMemoryContentRepository()),
    );
    expect(_homeRead, findsNothing);
    await tester.tapKey('tab.settings');
    expect(find.textContaining(' of 0'), findsNothing);
    await tester.tapKey('settings.library');
    expect(find.byKey(const Key('library.empty')), findsOneWidget);
    expect(find.text('Nothing here yet'), findsOneWidget);
    await tester.unmountApp();
  });

  testWidgets('a failing content source shows an error in the Library', (
    tester,
  ) async {
    await useTallSurface(tester);
    await tester.pumpSteadyApp(dependencies: _deps(content: _Failing()));
    expect(_homeRead, findsNothing);
    await _openLibrary(tester);
    expect(find.byKey(const Key('library.failed')), findsOneWidget);
    await tester.unmountApp();
  });

  testWidgets('while waiting for readings, Home offers a first read', (
    tester,
  ) async {
    await useTallSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(
        settings: onboarded.copyWith(
          activeSource: () => const SourceId('fake'),
        ),
        extraSources: [
          SourceOption(
            source: FakeGlucoseSource(id: const SourceId('fake')),
            name: 'Apple Health',
            description: 'x',
          ),
        ],
        content: InMemoryContentRepository(_snacks()),
      ),
    );
    expect(find.text('No readings yet'), findsOneWidget);
    final row = tester.widget<ReadRow>(_homeRead);
    expect(row.title, 'Read title 0');
    expect(row.reason, 'While you wait for readings');
    await tester.unmountApp();
  });
}

final class _Failing implements ContentRepository {
  @override
  Future<List<Snack>> all() async => throw StateError('boom');
  @override
  Future<Snack?> byId(String id) async => throw StateError('boom');
  @override
  Future<List<Snack>> byTopic(String topic) async => const [];
  @override
  Future<List<Snack>> byTrigger(String trigger) async => const [];
}
