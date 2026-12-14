@Tags(['golden'])
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steady/app/dependencies.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_features/steady_features.dart' show SteadyGuide;

import '../helpers/fakes.dart';
import '../helpers/pump_app.dart';

const _source = SnackSource(
  label: 'MedlinePlus: Blood Glucose',
  url: 'https://medlineplus.gov/bloodglucose.html',
);

List<Snack> _snacks() => [
  Snack(
    id: 'a',
    title: 'Why the sensor trails real life',
    body:
        'Glucose reaches the fluid under your skin a few minutes after it '
        'shows up in your blood.\n\nThe trend arrow helps here. It shows '
        'which way your readings have been heading.',
    takeaway: 'The arrow shows direction as well as the value.',
    topics: const ['cgm'],
    sources: const [_source],
  ),
  Snack(
    id: 'b',
    title: 'A short walk after eating',
    body: 'Working muscles take up glucose from the blood.',
    takeaway: 'Light movement helps many people.',
    topics: const ['movement'],
    sources: const [_source],
  ),
  Snack(
    id: 'c',
    title: 'Sleep leaves a mark on glucose',
    body: 'Short or broken sleep is linked with higher glucose.',
    takeaway: 'A poor night can show up the next day.',
    topics: const ['sleep'],
    sources: const [_source],
  ),
  Snack(
    id: 'd',
    title: 'The plate method',
    body: 'In this method, about half the plate is non-starchy vegetables.',
    takeaway: 'An easy starting point.',
    topics: const ['food'],
    sources: const [_source],
  ),
];

AppDependencies _deps({Map<String, DateTime> read = const {}}) =>
    fakeDependencies(
      settings: onboarded,
      content: InMemoryContentRepository(_snacks()),
      reads: InMemoryReadProgressStore(read),
    );

/// The Library in Settings, the reader, and Settings with its Library row.
void main() {
  Future<void> shot(WidgetTester tester, String name) => expectLater(
    find.byType(CupertinoApp),
    matchesGoldenFile('learn/$name.png'),
  );

  final earlier = testNow.subtract(const Duration(days: 3));

  Future<void> openSettings(
    WidgetTester tester, {
    Brightness brightness = Brightness.dark,
    double textScale = 1,
    Map<String, DateTime> read = const {},
  }) async {
    await usePhoneSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: _deps(read: read),
      brightness: brightness,
      textScale: textScale,
    );
    await tester.tapKey('tab.settings');
  }

  for (final (name, b, scale) in [
    ('library_dark', Brightness.dark, 1.0),
    ('library_light', Brightness.light, 1.0),
    ('library_large', Brightness.dark, 1.6),
  ]) {
    testWidgets(name, (tester) async {
      await openSettings(
        tester,
        brightness: b,
        textScale: scale,
        read: {'a': earlier, 'c': earlier},
      );
      await tester.tapKey('settings.library');
      await shot(tester, name);
      await tester.unmountApp();
    });
  }

  testWidgets('library, nothing read yet', (tester) async {
    await openSettings(tester);
    await tester.tapKey('settings.library');
    await shot(tester, 'library_unread');
    await tester.unmountApp();
  });

  testWidgets('library, everything read', (tester) async {
    await openSettings(
      tester,
      read: {
        for (final s in _snacks()) s.id: earlier,
        for (final g in SteadyGuide.values) g.readId: earlier,
      },
    );
    await tester.tapKey('settings.library');
    await shot(tester, 'library_all_read');
    await tester.unmountApp();
  });

  testWidgets('settings with the library row', (tester) async {
    await openSettings(tester, read: {'a': earlier});
    await tester.drag(
      find.byKey(const Key('settings.library')),
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
    await shot(tester, 'settings_library_row');
    await tester.unmountApp();
  });

  for (final (name, b, scale) in [
    ('reader_dark', Brightness.dark, 1.0),
    ('reader_light', Brightness.light, 1.0),
    ('reader_large', Brightness.dark, 1.6),
  ]) {
    testWidgets(name, (tester) async {
      await openSettings(tester, brightness: b, textScale: scale);
      await tester.tapKey('settings.library');
      await tester.tapKey('library.snack.a');
      await shot(tester, name);
      await tester.unmountApp();
    });
  }

  testWidgets('about Steady', (tester) async {
    await openSettings(tester);
    await tester.tapKey('settings.library');
    await tester.tapKey('library.guide.about');
    await shot(tester, 'about');
    await tester.unmountApp();
  });

  testWidgets('how the numbers are worked out', (tester) async {
    await openSettings(tester);
    await tester.tapKey('settings.library');
    await tester.tapKey('library.guide.methodology');
    await shot(tester, 'methodology');
    await tester.unmountApp();
  });
}
