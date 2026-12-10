import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:source_health/source_health.dart';
import 'package:source_health/testing.dart';
import 'package:source_librelinkup/source_librelinkup.dart';
import 'package:source_librelinkup/testing.dart';
import 'package:steady/app/dependencies.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';

import 'e2e_dependencies.dart';
import 'flow_helpers.dart';

/// A LibreLinkUp source already signed in to the fake service.
Future<LibreLinkUpSource> signedInLibreLinkUp(FakeClock clock) async {
  final server = FakeLibreLinkUpServer(clock: clock.call);
  final source = LibreLinkUpSource(
    client: server.client,
    clock: clock.call,
    store: InMemorySecretStore(),
    pollEvery: const Duration(days: 1),
  );
  await source.restore();
  final flow = source.createSetupFlow();
  await flow.submit(
    SetupFieldsInput({
      LluTexts.emailKey: server.email,
      LluTexts.passwordKey: server.password,
    }),
  );
  while (flow.current is SetupInfo) {
    await flow.submit(const SetupContinue());
  }
  await flow.cancel();
  return source;
}

/// Apple Health with two days of glucose from the sensor's app, ending
/// [endsAgo] (a day by default), and this morning's steps; connected only
/// when [connected].
Future<(HealthGlucoseSource, FakeHealthGateway)> appleHealth(
  FakeClock clock, {
  bool connected = false,
  Duration endsAgo = const Duration(days: 1),
  HealthPlatform platform = HealthPlatform.appleHealth,
}) async {
  final gateway =
      FakeHealthGateway(
        platform: platform,
        activity: [
          HealthActivityRecord(
            id: 'steps-8',
            kind: ActivitySampleKind.steps,
            start: DateTime(2026, 11, 30, 8),
            end: DateTime(2026, 11, 30, 9),
            value: 4210,
            sourceId: 'com.apple.health',
          ),
        ],
      )..addSeries(
        start: e2eNow.subtract(endsAgo + const Duration(days: 2)),
        count: 576,
      );
  final store = InMemorySecretStore();
  if (connected) {
    await store.write(HealthGlucoseSource.connectedKey, 'true');
  }
  final health = HealthGlucoseSource(
    gateway: gateway,
    clock: clock.call,
    store: store,
  );
  await health.restore();
  return (health, gateway);
}

/// Settings > Glucose source and From Apple Health, end to end, with
/// LibreLinkUp as the primary and Apple Health next to it: "Choose in
/// Apple Health" asks once for everything and then opens the settings;
/// Apple Health fills the older history; the Insights footnote says where
/// glucose came from; "Use LibreLinkUp" off keeps the sign-in and hides
/// saving; Sign Out asks first and leaves Apple Health as the source.
///
/// Shared by `test/e2e/` and `integration_test/`.
Future<void> glucoseSourceAndAppleHealth(WidgetTester tester) async {
  final clock = FakeClock(e2eNow);
  final llu = await signedInLibreLinkUp(clock);
  final (health, gateway) = await appleHealth(clock);
  final opened = <Uri>[];
  final deps = e2eDependencies(
    clock: clock,
    settings: const AppSettings(
      activeSource: SourceId.libreLinkUp,
      disclaimerAccepted: true,
      onboardingComplete: true,
    ),
    extraSources: [libreLinkUpOption(llu)],
    health: health,
    healthAccessUrl: Uri.parse('app-settings:'),
    openUrl: (u) async {
      opened.add(u);
      return true;
    },
  );
  await startApp(tester, deps);

  // Before Apple Health: LibreLinkUp alone, nothing from Apple Health.
  await tapKey(tester, 'tab.settings');
  expect(find.text('LibreLinkUp · just now'), findsOneWidget);
  expect(find.byKey(const Key('settings.export')), findsOneWidget);
  final choose = find.byKey(const Key('settings.health.choose'));
  await reveal(tester, choose);
  expect(find.text('None yet'), findsNWidgets(4));

  // The first time: one sheet for everything, then each kind is read.
  await tapKey(tester, 'settings.health.choose');
  expect(gateway.readAccessRequests, 1);
  await deps.refresh();
  await tester.pumpAndSettle();
  expect((await deps.settings.read()).activeSource, SourceId.libreLinkUp);
  expect(find.text('Today, 4,210'), findsOneWidget);
  expect(find.textContaining('Yesterday, '), findsOneWidget);
  await reveal(tester, find.byKey(const Key('settings.source')));
  expect(
    find.text('LibreLinkUp · just now · older from Apple Health'),
    findsOneWidget,
  );

  // After that it opens Steady's page in the system settings.
  await tapKey(tester, 'settings.health.choose');
  expect(opened, [Uri.parse('app-settings:')]);
  expect(gateway.readAccessRequests, 1);

  // Insights says where its numbers come from.
  await tapKey(tester, 'tab.insights');
  final note = find.byKey(const Key('insights.sources'));
  await reveal(tester, note);
  expect(
    find.descendant(of: note, matching: find.text('LibreLinkUp')),
    findsOneWidget,
  );
  expect(
    find.descendant(of: note, matching: find.text('Older from Apple Health')),
    findsOneWidget,
  );
  expect(
    find.descendant(of: note, matching: find.text('Steps')),
    findsOneWidget,
  );
  await tapKey(tester, 'insights.sources.link');
  await reveal(tester, find.byKey(const Key('settings.source')));
  expect(find.byKey(const Key('settings.data')), findsOneWidget);

  // The glucose source page.
  await tapKey(tester, 'settings.source');
  expect(find.text('Use LibreLinkUp'), findsOneWidget);
  expect(find.text('follower@example.com'), findsOneWidget);
  expect(find.text('Alex'), findsOneWidget);
  expect(find.text('Fills gaps'), findsOneWidget);
  expect(find.byKey(const Key('source.health')), findsNothing);
  expect(find.byKey(const Key('source.demo')), findsOneWidget);

  // Off: no new readings, still signed in, nothing to save.
  await tapKey(tester, 'sources.use');
  expect(
    tester.widget<CupertinoSwitch>(find.byKey(const Key('sources.use'))).value,
    isFalse,
  );
  expect(llu.account, isNotNull);
  await tapKey(tester, 'page.back');
  await reveal(tester, find.byKey(const Key('settings.source')));
  expect(find.text('LibreLinkUp · Off'), findsOneWidget);
  expect(find.byKey(const Key('settings.export')), findsNothing);

  // On again, then Sign Out: asked first, Cancel keeps it.
  await tapKey(tester, 'settings.source');
  await tapKey(tester, 'sources.use');
  await tapKey(tester, 'sources.signout');
  await tapKey(tester, 'sources.signout.cancel');
  expect(llu.account, isNotNull);
  await tapKey(tester, 'sources.signout');
  await tapKey(tester, 'sources.signout.confirm');
  expect(llu.account, isNull);
  expect((await deps.settings.read()).activeSource, isNull);
  expect(find.text('Connect LibreLinkUp'), findsOneWidget);
  await tapKey(tester, 'page.back');
  await reveal(tester, find.byKey(const Key('settings.source')));
  expect(find.textContaining('Apple Health · '), findsOneWidget);

  await endApp(tester);
  await llu.dispose();
  await health.dispose();
}
