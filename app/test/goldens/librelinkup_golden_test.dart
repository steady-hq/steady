@Tags(['golden'])
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:source_librelinkup/source_librelinkup.dart';
import 'package:source_librelinkup/testing.dart';
import 'package:steady/app/dependencies.dart';
import 'package:steady_core/steady_core.dart' show WorkoutImportState;
import 'package:steady_core/testing.dart';

import '../helpers/fakes.dart';
import '../helpers/pump_app.dart';

/// The LibreLinkUp setup states, rendered by the generic setup screen from
/// the real source against the in-memory service.
void main() {
  Future<void> shot(WidgetTester tester, String name) => expectLater(
    find.byType(CupertinoApp),
    matchesGoldenFile('sources/$name.png'),
  );

  Finder input(String key) => find.descendant(
    of: find.byKey(Key('setup.field.$key')),
    matching: find.byType(EditableText),
  );

  testWidgets('sign in, wrong password, terms, done', (tester) async {
    final clock = FakeClock(DateTime(2026, 11, 30, 9, 41));
    final server = FakeLibreLinkUpServer(
      clock: clock.call,
      pendingSteps: ['tou'],
    );
    final source = LibreLinkUpSource(
      client: server.client,
      clock: clock.call,
      store: InMemorySecretStore(),
      pollEvery: const Duration(days: 1),
    );
    await usePhoneSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(
        settings: onboarded,
        extraSources: [libreLinkUpOption(source)],
        // Connected, it offers to save to Apple Health.
        exportTarget: FakeGlucoseExportTarget(),
      ),
    );
    await tester.tapKey('tab.settings');
    await tester.tapKey('settings.source');
    await tester.tapKey('source.librelinkup');
    // Sign In waits for both fields.
    await shot(tester, 'librelinkup_sign_in');

    await tester.enterText(input('email'), server.email);
    await tester.enterText(input('password'), 'not it');
    await tester.tapKey('setup.action');
    await shot(tester, 'librelinkup_wrong_password');

    await tester.enterText(input('password'), server.password);
    await tester.tapKey('setup.action');
    await shot(tester, 'librelinkup_terms');

    await tester.tapKey('setup.action');
    await shot(tester, 'librelinkup_done');
    await tester.unmountApp();
    await source.dispose();
  });

  testWidgets('an account that follows two people: choose who', (tester) async {
    final clock = FakeClock(DateTime(2026, 11, 30, 9, 41));
    final server = FakeLibreLinkUpServer(
      clock: clock.call,
      connections: [
        (id: 'p-sam', firstName: 'Sam'),
        (id: 'p-kim', firstName: 'Kim'),
      ],
      valuesFor: {
        'p-sam': (m) => 100 + 15 * ((m ~/ 5) % 24 - 12).abs() / 12,
        'p-kim': (m) => 150 + 40 * ((m ~/ 5) % 36 - 18).abs() / 18,
      },
    );
    final source = LibreLinkUpSource(
      client: server.client,
      clock: clock.call,
      store: InMemorySecretStore(),
      pollEvery: const Duration(days: 1),
    );
    await usePhoneSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(
        now: clock(),
        settings: onboarded,
        extraSources: [libreLinkUpOption(source)],
      ),
    );
    await tester.tapKey('tab.settings');
    await tester.tapKey('settings.source');
    await tester.tapKey('source.librelinkup');
    await tester.enterText(input('email'), server.email);
    await tester.enterText(input('password'), server.password);
    await tester.tapKey('setup.action');
    await shot(tester, 'librelinkup_done_two_people');

    await tester.tapKey('setup.action');
    await shot(tester, 'librelinkup_people');

    await tester.tapKey('page.back');
    await tester.tapKey('tab.home');
    await shot(tester, 'librelinkup_home_first_person');

    await tester.tapKey('tab.settings');
    await tester.tapKey('settings.source');
    await tester.tapKey('sources.person.p-kim');
    await shot(tester, 'librelinkup_choose_person');

    await tester.tapKey('sources.person.confirm');
    await tester.pumpAndSettle();
    await shot(tester, 'librelinkup_people_chosen');

    await tester.tapKey('page.back');
    await tester.tapKey('tab.home');
    await tester.pumpAndSettle();
    await shot(tester, 'librelinkup_home_second_person');
    await tester.unmountApp();
    await source.dispose();
  });

  testWidgets('choosing another person while saving to Apple Health', (
    tester,
  ) async {
    final clock = FakeClock(DateTime(2026, 11, 30, 9, 41));
    final server = FakeLibreLinkUpServer(
      clock: clock.call,
      connections: [
        (id: 'p-sam', firstName: 'Sam'),
        (id: 'p-kim', firstName: 'Kim'),
      ],
    );
    final source = LibreLinkUpSource(
      client: server.client,
      clock: clock.call,
      store: InMemorySecretStore(),
      pollEvery: const Duration(days: 1),
    );
    await usePhoneSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(
        now: clock(),
        settings: onboarded,
        extraSources: [libreLinkUpOption(source)],
        exportTarget: FakeGlucoseExportTarget(),
        glucoseExport: InMemoryWorkoutImportStore(
          WorkoutImportState(enabled: true),
        ),
      ),
    );
    await tester.tapKey('tab.settings');
    await tester.tapKey('settings.source');
    await tester.tapKey('source.librelinkup');
    await tester.enterText(input('email'), server.email);
    await tester.enterText(input('password'), server.password);
    await tester.tapKey('setup.action');
    await tester.tapKey('setup.action');
    await tester.tapKey('sources.person.p-kim');
    await shot(tester, 'librelinkup_choose_person_saving');

    await tester.tapKey('sources.person.confirm');
    await tester.pumpAndSettle();
    await tester.tapKey('page.back');
    await shot(tester, 'librelinkup_saving_after_switch');
    await tester.unmountApp();
    await source.dispose();
  });
}
