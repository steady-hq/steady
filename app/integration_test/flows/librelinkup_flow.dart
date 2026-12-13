import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:source_librelinkup/source_librelinkup.dart';
import 'package:source_librelinkup/testing.dart';
import 'package:steady/app/dependencies.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';

import 'e2e_dependencies.dart';
import 'flow_helpers.dart';

/// Connecting LibreLinkUp through the real setup screen: sign in with a
/// hidden password, accept the updated terms, and see the live value on
/// Today. The service is an in-memory fake with the real response shapes
/// (region redirect included), so it runs headless and on a device with no
/// account or network.
///
/// Shared by `test/e2e/` and `integration_test/`.
Future<void> connectLibreLinkUp(WidgetTester tester) async {
  const email = 'follower@example.com', password = 'correct horse';
  final clock = FakeClock(e2eNow);
  final server = FakeLibreLinkUpServer(
    clock: clock.call,
    email: email,
    password: password,
    pendingSteps: ['tou'],
  );
  final store = InMemorySecretStore();
  final source = LibreLinkUpSource(
    client: server.client,
    clock: clock.call,
    store: store,
    // Flows drive time explicitly; keep the poll timer out of the way.
    pollEvery: const Duration(days: 1),
  );
  await source.restore();
  final deps = e2eDependencies(
    clock: clock,
    settings: const AppSettings(
      disclaimerAccepted: true,
      onboardingComplete: true,
    ),
    extraSources: [libreLinkUpOption(source)],
  );
  await startApp(tester, deps);

  await tapKey(tester, 'tab.settings');
  await tapKey(tester, 'settings.source');
  await tapKey(tester, 'source.librelinkup');
  expect(find.text('Sign in to LibreLinkUp'), findsOneWidget);

  Finder input(String key) => find.descendant(
    of: find.byKey(Key('setup.field.$key')),
    matching: find.byType(EditableText),
  );
  expect(tester.widget<EditableText>(input('password')).obscureText, isTrue);

  // A wrong password first: asked again, nothing stored.
  await tester.enterText(input('email'), email);
  await tester.enterText(input('password'), 'wrong');
  await tapKey(tester, 'setup.action');
  expect(find.text(LluTexts.wrongPassword), findsOneWidget);
  expect(await store.read(LluSession.storeKey), isNull);

  await tester.enterText(input('password'), password);
  await tapKey(tester, 'setup.action');
  expect(find.text('Accept the LibreLinkUp terms'), findsOneWidget);
  await tapKey(tester, 'setup.action');
  expect(find.text('Connected to LibreLinkUp'), findsOneWidget);
  expect(find.textContaining('Showing glucose shared by Alex'), findsOneWidget);
  expect(find.textContaining('Found 144 readings'), findsOneWidget);
  await tapKey(tester, 'setup.action');
  // The glucose source page: in use, with the account it reads.
  expect(find.text('Use LibreLinkUp'), findsOneWidget);
  expect(find.text(email), findsOneWidget);
  expect(find.text('Alex'), findsOneWidget);
  await tapKey(tester, 'page.back');
  expect(find.text('LibreLinkUp · just now'), findsOneWidget);

  // Home shows the synced history from LibreLinkUp.
  await tapKey(tester, 'tab.home');
  expect(find.textContaining('LibreLinkUp · 1 min ago'), findsOneWidget);

  // A minute later the live poll brings the current value.
  clock.advance(const Duration(minutes: 1));
  await source.poll();
  await tester.pumpAndSettle();
  expect(find.textContaining('LibreLinkUp · just now'), findsOneWidget);
  expect(find.text('140'), findsWidgets);

  // The sign-in is in the secret store, and nowhere in the log.
  expect(await store.read(LluSession.storeKey), contains(password));
  final log = deps.log.asText();
  expect(log, isNot(contains(password)));
  expect(log, isNot(contains(email)));

  await endApp(tester);
  await source.dispose();
}

/// An account that follows two people: Settings lists both under Shared
/// by, and choosing the other one (after the sheet that says what goes)
/// replaces the readings on Home with theirs.
///
/// Shared by `test/e2e/` and `integration_test/`.
Future<void> chooseLibreLinkUpPerson(WidgetTester tester) async {
  final clock = FakeClock(e2eNow);
  final server = FakeLibreLinkUpServer(
    clock: clock.call,
    connections: [
      (id: 'p-sam', firstName: 'Sam'),
      (id: 'p-kim', firstName: 'Kim'),
    ],
    valuesFor: {'p-sam': (_) => 95, 'p-kim': (_) => 163},
  );
  final source = LibreLinkUpSource(
    client: server.client,
    clock: clock.call,
    store: InMemorySecretStore(),
    pollEvery: const Duration(days: 1),
  );
  await source.restore();
  final deps = e2eDependencies(
    clock: clock,
    settings: const AppSettings(
      disclaimerAccepted: true,
      onboardingComplete: true,
    ),
    extraSources: [libreLinkUpOption(source)],
  );
  await startApp(tester, deps);

  await tapKey(tester, 'tab.settings');
  await tapKey(tester, 'settings.source');
  await tapKey(tester, 'source.librelinkup');
  Finder input(String key) => find.descendant(
    of: find.byKey(Key('setup.field.$key')),
    matching: find.byType(EditableText),
  );
  await tester.enterText(input('email'), server.email);
  await tester.enterText(input('password'), server.password);
  await tapKey(tester, 'setup.action');
  expect(find.textContaining('follows 2 people'), findsOneWidget);
  await tapKey(tester, 'setup.action');

  // Both people, Sam (the first) checked.
  expect(find.byKey(const Key('sources.people')), findsOneWidget);
  expect(find.byKey(const Key('sources.sharedBy')), findsNothing);
  await tapKey(tester, 'page.back');
  await tapKey(tester, 'tab.home');
  expect(find.text('95'), findsWidgets);
  expect(find.text('163'), findsNothing);

  await tapKey(tester, 'tab.settings');
  await tapKey(tester, 'settings.source');
  // Cancel keeps Sam.
  await tapKey(tester, 'sources.person.p-kim');
  expect(
    find.textContaining('LibreLinkUp readings from this phone'),
    findsOneWidget,
  );
  await tapKey(tester, 'sources.person.cancel');
  expect(source.account!.personId, 'p-sam');

  await tapKey(tester, 'sources.person.p-kim');
  await tapKey(tester, 'sources.person.confirm');
  await tester.pumpAndSettle();
  expect(source.account!.personId, 'p-kim');
  await tapKey(tester, 'page.back');
  await tapKey(tester, 'tab.home');
  await tester.pumpAndSettle();
  expect(find.text('163'), findsWidgets);
  expect(find.text('95'), findsNothing);

  await endApp(tester);
  await source.dispose();
}

/// With "Save to Apple Health" on, choosing another followed person says
/// that saving turns off and turns it off, so the new person's readings
/// never land in Apple Health next to the previous person's.
///
/// Shared by `test/e2e/` and `integration_test/`.
Future<void> chooseLibreLinkUpPersonWhileSaving(WidgetTester tester) async {
  final clock = FakeClock(e2eNow);
  final server = FakeLibreLinkUpServer(
    clock: clock.call,
    connections: [
      (id: 'p-sam', firstName: 'Sam'),
      (id: 'p-kim', firstName: 'Kim'),
    ],
    valuesFor: {'p-sam': (_) => 95, 'p-kim': (_) => 163},
  );
  final source = LibreLinkUpSource(
    client: server.client,
    clock: clock.call,
    store: InMemorySecretStore(),
    pollEvery: const Duration(days: 1),
  );
  await source.restore();
  final health = FakeGlucoseExportTarget();
  final saving = InMemoryWorkoutImportStore(WorkoutImportState(enabled: true));
  final deps = e2eDependencies(
    clock: clock,
    settings: const AppSettings(
      disclaimerAccepted: true,
      onboardingComplete: true,
    ),
    extraSources: [libreLinkUpOption(source)],
    exportTarget: health,
    glucoseExport: saving,
  );
  await startApp(tester, deps);

  await tapKey(tester, 'tab.settings');
  await tapKey(tester, 'settings.source');
  await tapKey(tester, 'source.librelinkup');
  Finder input(String key) => find.descendant(
    of: find.byKey(Key('setup.field.$key')),
    matching: find.byType(EditableText),
  );
  await tester.enterText(input('email'), server.email);
  await tester.enterText(input('password'), server.password);
  await tapKey(tester, 'setup.action');
  await tapKey(tester, 'setup.action');
  await tester.pumpAndSettle();
  // Sam's readings are saved, as the person asked.
  expect(health.saved, isNotEmpty);
  expect(health.saved.every((r) => r.mgdl == 95), isTrue);
  final samSaved = health.saved.length;

  await tapKey(tester, 'sources.person.p-kim');
  expect(find.textContaining('Saving to Apple Health turns off'), findsOne);
  await tapKey(tester, 'sources.person.confirm');
  await tester.pumpAndSettle();
  expect(source.account!.personId, 'p-kim');
  expect((await saving.read()).enabled, isFalse);

  // Kim's readings are on Home, and none of them went to Apple Health.
  await tapKey(tester, 'page.back');
  await tapKey(tester, 'tab.home');
  await tester.pumpAndSettle();
  expect(find.text('163'), findsWidgets);
  expect(health.saved, hasLength(samSaved));
  expect(health.saved.any((r) => r.mgdl == 163), isFalse);

  await endApp(tester);
  await source.dispose();
}
