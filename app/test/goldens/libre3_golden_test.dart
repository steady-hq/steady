@Tags(['golden'])
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:source_libre3_ble/source_libre3_ble.dart';
import 'package:source_libre3_ble/testing.dart';
import 'package:steady/app/libre3_source.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';

import '../helpers/fakes.dart';
import '../helpers/pump_app.dart';

/// Setting up a Libre 3 sensor over Bluetooth: the source list, the
/// warning, the missing account, the scan, a failure and the end.
void main() {
  testWidgets('libre 3 setup', (tester) async {
    Future<void> shot(String name) => expectLater(
      find.byType(CupertinoApp),
      matchesGoldenFile('libre3/$name.png'),
    );
    final clock = FakeClock(DateTime(2026, 11, 30, 9, 41));
    var accountKnown = false;
    final pairer = FakePairer();
    final source = Libre3BleSource(
      transport: FakeLibre3Sensor(),
      authorizer: FakeAuthorizer(),
      pairer: pairer,
      store: SecretLibre3PairingStore(InMemorySecretStore()),
      canPair: () async => accountKnown,
      clock: clock.call,
    );
    await usePhoneSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(
        settings: onboarded,
        extraSources: [libre3Option(source)],
      ),
    );
    await tester.tapKey('tab.settings');
    await tester.tapKey('settings.source');
    await shot('sources');
    await tester.tapKey('source.libre3_ble');
    await shot('warning');
    await tester.tapKey('setup.action');
    await shot('receiver_id');
    await tester.tapKey('setup.action');
    await shot('needs_account');
    accountKnown = true;
    await tester.tapKey('setup.action');
    await tester.enterText(find.byType(EditableText), '0x1a2b');
    await tester.pumpAndSettle();
    await tester.tapKey('setup.action');
    await shot('receiver_id_wrong');
    await tester.enterText(find.byType(EditableText), '0x1a2b3c4d');
    await tester.pumpAndSettle();
    await tester.tapKey('setup.action');
    await shot('scan');
    pairer.fail = const SourceException(SourceErrorKind.authFailed);
    await tester.tapKey('setup.action');
    await shot('refused');
    pairer.fail = null;
    await tester.tapKey('setup.action');
    await tester.tapKey('setup.action');
    await tester.tapKey('setup.action');
    expect(pairer.receiverIds.last, 0x1a2b3c4d);
    await shot('done');
    await tester.unmountApp();
    await source.dispose();
  });
}
