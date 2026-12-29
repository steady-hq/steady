import 'dart:math';
import 'dart:typed_data';

import 'package:source_libre3_ble/source_libre3_ble.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:test/test.dart';

import 'support/fake_central.dart';
import 'support/fake_handshake_sensor.dart';
import 'support/fake_sensor.dart';

void main() {
  const address = 'E4:2A:11:22:33:44';
  const iosId = '6f1c0a52-0000-4000-8000-00000000abcd';

  late FakeLibre3Sensor sensor;
  late FakeCentral central;

  CentralLibre3Transport build({String deviceId = iosId, String? name}) {
    sensor = FakeLibre3Sensor();
    central = FakeCentral(
      sensor,
      deviceId: deviceId,
      name: name ?? 'E42A11223344',
    );
    return CentralLibre3Transport(
      central,
      scanTimeout: const Duration(milliseconds: 50),
      stepTimeout: const Duration(milliseconds: 50),
    );
  }

  Matcher fails(SourceErrorKind kind) =>
      throwsA(isA<SourceException>().having((e) => e.kind, 'kind', kind));

  test('finds the sensor by its advertised name among others', () async {
    final transport = build();
    central.others.addAll(const [
      BleScanResult(deviceId: 'other-1', name: 'E42A99999999'),
      BleScanResult(deviceId: 'other-2'),
    ]);
    await transport.connect(address);
    expect(central.connected, [iosId]);
  });

  test('matches the address where the platform exposes it', () async {
    final transport = build(deviceId: 'e4:2a:11:22:33:44', name: '');
    central.name = null;
    await transport.connect(address);
    expect(central.connected, ['e4:2a:11:22:33:44']);
  });

  test('reconnects to the remembered device without scanning', () async {
    final transport = build();
    await transport.connect(address);
    await transport.connect(address);
    expect(central.scans, 1);
    expect(central.connected, [iosId, iosId]);
  });

  test('scans again when the platform forgot the device', () async {
    final transport = build();
    await transport.connect(address);
    central.forgetDevice = true;
    await transport.connect(address);
    expect(central.scans, 2);
    expect(central.connected, [iosId, iosId]);
  });

  test('a sensor out of range is not found, after the timeout', () async {
    final transport = build();
    central.inRange = false;
    await expectLater(
      transport.connect(address),
      fails(SourceErrorKind.sensorNotFound),
    );
  });

  test('Bluetooth being off passes through', () async {
    final transport = build();
    central.bluetoothOff = true;
    await expectLater(
      transport.connect(address),
      fails(SourceErrorKind.bluetoothOff),
    );
  });

  test('nothing works before connecting', () async {
    final transport = build();
    expect(
      () => transport.notifications(Libre3Characteristic.glucoseData),
      fails(SourceErrorKind.sensorNotFound),
    );
    await expectLater(
      transport.write(Libre3Characteristic.patchControl, Uint8List(1)),
      fails(SourceErrorKind.sensorNotFound),
    );
  });

  test('a write waits for subscriptions and uses the right service', () async {
    final transport = build();
    await transport.connect(address);
    final got = <Uint8List>[];
    transport.notifications(Libre3Characteristic.patchStatus).listen(got.add);
    transport
        .notifications(Libre3Characteristic.secCommandResponse)
        .listen((_) {});
    await transport.write(Libre3Characteristic.patchControl, Uint8List(3));
    expect(central.subscribed, ['patchStatus', 'secCommandResponse']);
    expect(central.writes, ['patchControl']);
  });

  test('a call that never returns becomes an error', () async {
    final transport = build();
    await transport.connect(address);
    central.hangWrites = true;
    await expectLater(
      transport.write(Libre3Characteristic.patchControl, Uint8List(3)),
      fails(SourceErrorKind.unknown),
    );
  });

  test('pair and read through central, handshake and source', () async {
    final random = Random(11);
    final handshakeSensor = FakeHandshakeSensor(
      random: random,
      blePin: testPairing.blePin,
    );
    final central = FakeCentral(
      handshakeSensor,
      deviceId: iosId,
      name: testPairing.advertisedName,
    );
    final now = DateTime.utc(2026, 12, 2, 12);
    final store = InMemoryLibre3PairingStore();
    final source = Libre3BleSource(
      transport: CentralLibre3Transport(central),
      authorizer: Libre3Handshake(
        credentials: FixedCredentials([testCredential('prod', Random(12))]),
        random: random,
        sensorSigningKeys: [handshakeSensor.signingPublicKey],
        stepTimeout: const Duration(milliseconds: 200),
      ),
      pairer: FakePairer(),
      store: store,
      clock: FakeClock(now).call,
    );

    final flow = source.createSetupFlow();
    await flow.submit(const SetupContinue());
    await flow.submit(const SetupContinue());
    expect(flow.current, isA<SetupDone>());
    expect((await store.load())!.authKey, hasLength(16));

    await pumpEventQueue();
    handshakeSensor.sendMinute(3000, 127);
    await pumpEventQueue();
    final readings = await source.fetch(now, now.add(const Duration(hours: 1)));
    expect(readings.single.mgdl, 127);
    await source.dispose();
  });
}
