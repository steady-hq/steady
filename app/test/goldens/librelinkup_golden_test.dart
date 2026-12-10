@Tags(['golden'])
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:source_librelinkup/source_librelinkup.dart';
import 'package:source_librelinkup/testing.dart';
import 'package:steady/app/dependencies.dart';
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
}
