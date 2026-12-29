import 'package:flutter_test/flutter_test.dart';
import 'package:source_libre3_ble/source_libre3_ble.dart';
import 'package:source_libre3_ble/testing.dart';
import 'package:steady/app/libre3_source.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';

import 'e2e_dependencies.dart';
import 'flow_helpers.dart';

/// Connecting a sensor directly through the real setup screen: the warning
/// first, the LibreLinkUp account it needs, the scan, then readings on Home
/// that go on after the connection dropped. The sensor is a fake that
/// speaks the real encrypted frames, so no radio is needed.
///
/// Shared by `test/e2e/` and `integration_test/`.
Future<void> connectLibre3(WidgetTester tester) async {
  final clock = FakeClock(e2eNow);
  final sensor = FakeLibre3Sensor();
  final store = InMemorySecretStore();
  var accountKnown = false;
  final source = Libre3BleSource(
    transport: sensor,
    authorizer: FakeAuthorizer(),
    pairer: FakePairer(),
    store: SecretLibre3PairingStore(store),
    canPair: () async => accountKnown,
    clock: clock.call,
  );
  final deps = e2eDependencies(
    clock: clock,
    settings: const AppSettings(
      disclaimerAccepted: true,
      onboardingComplete: true,
    ),
    extraSources: [libre3Option(source)],
  );
  await startApp(tester, deps);

  await tapKey(tester, 'tab.settings');
  await tapKey(tester, 'settings.source');
  await tapKey(tester, 'source.libre3_ble');
  expect(find.text('This takes over your sensor'), findsWidgets);
  expect(find.textContaining('Steady has no alarms'), findsOneWidget);
  await tapKey(tester, 'setup.action');

  // Without LibreLinkUp or a receiver id the account is not known.
  expect(find.text('Which app started your sensor?'), findsOneWidget);
  await tapKey(tester, 'setup.action');
  expect(find.text('Connect LibreLinkUp first'), findsOneWidget);
  expect(sensor.connects, 0);
  accountKnown = true;
  await tapKey(tester, 'setup.action');
  await tapKey(tester, 'setup.action');

  expect(find.text('Scan your sensor'), findsOneWidget);
  await tapKey(tester, 'setup.action');
  expect(find.text('Sensor connected'), findsOneWidget);
  expect(await store.read(SecretLibre3PairingStore.storeKey), isNotNull);
  await tapKey(tester, 'setup.action');
  await tapKey(tester, 'page.back');

  // The sensor's first minute.
  sensor.sendMinute(3000, 118);
  await tester.pumpAndSettle();
  await tapKey(tester, 'tab.home');
  expect(find.text('118'), findsWidgets);

  // The connection drops and comes back by itself.
  sensor.drop();
  await tester.pumpAndSettle();
  expect(sensor.connects, 2);
  clock.advance(const Duration(minutes: 1));
  sensor.sendMinute(3001, 121);
  await tester.pumpAndSettle();
  expect(find.text('121'), findsWidgets);

  await endApp(tester);
  await source.dispose();
}
