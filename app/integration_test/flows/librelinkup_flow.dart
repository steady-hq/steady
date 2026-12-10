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
