import 'dart:typed_data';

import 'package:source_libre3_ble/source_libre3_ble.dart';
import 'package:source_libre3_ble/testing.dart';
import 'package:steady_core/contracts.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime.utc(2026, 11, 30, 12);
  // The sensor is at minute 3000 when the app connects.
  const firstMinute = 3000;
  final sensorStart = now.subtract(const Duration(minutes: firstMinute));

  late FakeLibre3Sensor sensor;
  late FakeAuthorizer authorizer;
  late FakePairer pairer;
  late InMemoryLibre3PairingStore store;
  late FakeClock clock;
  late List<String> log;
  var accountKnown = true;

  Libre3BleSource build({bool paired = true}) {
    sensor = FakeLibre3Sensor();
    authorizer = FakeAuthorizer();
    pairer = FakePairer();
    store = InMemoryLibre3PairingStore(paired ? testPairing : null);
    clock = FakeClock(now);
    log = [];
    return Libre3BleSource(
      transport: sensor,
      authorizer: authorizer,
      pairer: pairer,
      store: store,
      clock: clock.call,
      canPair: () async => accountKnown,
      retryDelays: const [Duration(milliseconds: 1)],
      log: log.add,
    );
  }

  final sources = Expando<FakeLibre3Sensor>();

  glucoseSourceContract(
    name: 'libre3_ble',
    create: () async {
      final source = build();
      sources[source] = sensor;
      await source.start();
      for (var m = 0; m < 30; m++) {
        sensor.sendMinute(firstMinute + m, 110 + m);
      }
      return source;
    },
    window: TimeRange(
      now.subtract(const Duration(hours: 1)),
      now.add(const Duration(hours: 1)),
    ),
    emitLive: (source) => sources[source]!.sendMinute(firstMinute + 40, 150),
    dispose: (source) => (source as Libre3BleSource).dispose(),
  );

  group('Libre3BleSource', () {
    late Libre3BleSource source;

    tearDown(() => source.dispose());

    test('starts at needsSetup with no saved sensor', () async {
      source = build(paired: false);
      await source.start();
      expect((await source.status.first).state, SourceState.needsSetup);
      expect(sensor.connectedTo, isNull);
      await expectLater(
        source.fetch(now, now.add(const Duration(hours: 1))),
        throwsA(isA<SourceException>()),
      );
    });

    test('reconnects to the saved sensor without a new scan', () async {
      source = build();
      await source.start();
      expect(sensor.connectedTo, testPairing.bleAddress);
      expect((await source.status.first).state, SourceState.connected);
    });

    test('a minute gives a live reading and the 5-minute record', () async {
      source = build();
      await source.start();
      final batch = source.watch().first;
      sensor.sendMinute(firstMinute, 142, trend: 4);
      expect(await batch, [
        GlucoseReading(
          // Minute 2980: the newest 5-minute record, 17 minutes behind.
          time: sensorStart.add(const Duration(minutes: 2980)),
          mgdl: 141,
          source: SourceId.libre3Ble,
        ),
        GlucoseReading(
          time: now,
          mgdl: 142,
          source: SourceId.libre3Ble,
          kind: ReadingKind.live,
          trend: Trend.rising,
        ),
      ]);
    });

    test('times come from the sensor minute, not from arrival', () async {
      source = build();
      await source.start();
      sensor.sendMinute(firstMinute, 120);
      // The next frame arrives late, as after a short radio gap.
      clock.advance(const Duration(minutes: 3, seconds: 20));
      sensor.sendMinute(firstMinute + 1, 121);
      final live = (await source.fetch(
        now,
        now.add(const Duration(hours: 1)),
      )).where((r) => r.kind == ReadingKind.live);
      expect(live.map((r) => r.time), [
        now,
        now.add(const Duration(minutes: 1)),
      ]);
      expect((await store.load())!.sensorStart, sensorStart);
    });

    test('a repeated minute or record is delivered once', () async {
      source = build();
      await source.start();
      final batches = <List<GlucoseReading>>[];
      final sub = source.watch().listen(batches.add);
      sensor
        ..sendMinute(firstMinute, 120)
        ..sendMinute(firstMinute, 120)
        ..sendMinute(firstMinute + 1, 121);
      await pumpEventQueue();
      await sub.cancel();
      // Minutes 3000 and 3001 share the 5-minute record of minute 2980.
      expect(batches.map((b) => b.length), [2, 1]);
      expect(batches.last.single.kind, ReadingKind.live);
    });

    test('hidden values and the warm-up hour give no reading', () async {
      source = build();
      await source.start();
      sensor
        ..sendRealtime(
          realtimePlaintext(lifeCount: firstMinute, currentWord: 0x8000 | 90),
        )
        ..sendRealtime(
          realtimePlaintext(lifeCount: firstMinute + 1, currentWord: 0x2000),
        );
      expect(await source.fetch(sensorStart, now.add(_day)), isEmpty);

      await source.disconnect();
      source = build();
      await source.start();
      sensor.sendMinute(30, 100);
      expect(await source.fetch(now.subtract(_day), now.add(_day)), isEmpty);
    });

    test('history pages fill in older 5-minute records', () async {
      source = build();
      await source.start();
      sensor
        ..sendMinute(firstMinute, 120)
        ..sendHistoryPage(2900, [100, 101, 0x8000, 103, 104, 105])
        ..sendHistoryPage(2900, [100, 101, 0x8000, 103, 104, 105]);
      final history = (await source.fetch(
        sensorStart,
        now,
      )).where((r) => r.kind == ReadingKind.history).toList();
      expect(history.map((r) => r.mgdl), [100, 101, 103, 104, 105, 119]);
      expect(
        history.first.time,
        sensorStart.add(const Duration(minutes: 2900)),
      );
    });

    test('a frame that does not decrypt is logged and ignored', () async {
      source = build();
      await source.start();
      sensor
        ..notify(Libre3Characteristic.glucoseData, List.filled(15, 1))
        ..notify(Libre3Characteristic.glucoseData, List.filled(20, 2))
        ..notify(Libre3Characteristic.patchStatus, List.filled(18, 3))
        // A stray half frame must not shift the next good one.
        ..notify(Libre3Characteristic.glucoseData, List.filled(20, 4))
        ..sendMinute(firstMinute, 120);
      expect(log.skip(2), [
        'glucoseData: frame did not decrypt',
        'patchStatus: frame did not decrypt',
        'glucoseData: stray 20-byte notification',
      ]);
      expect((await source.status.first).state, SourceState.connected);
      expect(
        (await source.fetch(now, now.add(_day))).single.kind,
        ReadingKind.live,
      );
    });

    test('an ended sensor becomes a sensorEnded error', () async {
      source = build();
      await source.start();
      sensor.sendPatchStatus();
      expect((await source.status.first).state, SourceState.connected);
      sensor.sendPatchStatus(errorData: 5, state: 5);
      final status = await source.status.first;
      expect(status.error, SourceErrorKind.sensorEnded);
    });

    test('a failed reconnect is an error status, not a crash', () async {
      source = build();
      authorizer.fail = const SourceException(SourceErrorKind.authFailed);
      await source.start();
      expect((await source.status.first).error, SourceErrorKind.authFailed);

      await source.dispose();
      source = build();
      sensor.failConnect = const SourceException(
        SourceErrorKind.sensorNotFound,
      );
      await source.start();
      expect((await source.status.first).error, SourceErrorKind.sensorNotFound);
    });

    Future<void> aWhile() =>
        Future<void>.delayed(const Duration(milliseconds: 40));

    test('a dropped connection comes back and goes on delivering', () async {
      source = build();
      await source.start();
      sensor.sendMinute(firstMinute, 120);
      sensor.failConnect = const SourceException(
        SourceErrorKind.sensorNotFound,
      );
      sensor.drop();
      await aWhile();
      expect((await source.status.first).error, SourceErrorKind.sensorNotFound);

      sensor.failConnect = null;
      await aWhile();
      expect((await source.status.first).state, SourceState.connected);
      sensor.sendMinute(firstMinute + 5, 125);
      final live = (await source.fetch(
        now,
        now.add(_day),
      )).where((r) => r.kind == ReadingKind.live);
      expect(live.map((r) => r.mgdl), [120, 125]);
    });

    test('a sensor out of range at launch is tried again', () async {
      source = build();
      sensor.failConnect = const SourceException(
        SourceErrorKind.sensorNotFound,
      );
      await source.start();
      sensor.failConnect = null;
      await aWhile();
      expect((await source.status.first).state, SourceState.connected);
    });

    test('a sensor that keeps refusing is left alone', () async {
      source = build();
      await source.start();
      authorizer.fail = const SourceException(SourceErrorKind.authFailed);
      sensor.drop();
      await aWhile();
      expect(authorizer.attempts, 1 + 3);
      expect((await source.status.first).error, SourceErrorKind.authFailed);
    });

    test('an ended sensor is not looked for', () async {
      source = build();
      await source.start();
      sensor
        ..sendPatchStatus(errorData: 5, state: 5)
        ..drop();
      await aWhile();
      expect(sensor.connects, 1);
      expect((await source.status.first).error, SourceErrorKind.sensorEnded);
    });

    test('disconnecting ends the attempts to reconnect', () async {
      source = build();
      await source.start();
      sensor.failConnect = const SourceException(
        SourceErrorKind.sensorNotFound,
      );
      sensor.drop();
      await aWhile();
      await source.disconnect();
      final connects = sensor.connects;
      sensor.failConnect = null;
      await aWhile();
      expect(sensor.connects, connects);
      expect((await source.status.first).state, SourceState.needsSetup);
      expect(await store.load(), isNull);
    });

    test('disconnect forgets the sensor and its readings', () async {
      source = build();
      await source.start();
      sensor.sendMinute(firstMinute, 120);
      await source.disconnect();
      expect(await store.load(), isNull);
      expect(sensor.connectedTo, isNull);
      await expectLater(
        source.fetch(now, now.add(_day)),
        throwsA(isA<SourceException>()),
      );
    });

    group('setup', () {
      test('warns first, then scans, connects and saves', () async {
        source = build(paired: false);
        final flow = source.createSetupFlow();
        final steps = <SetupStep>[];
        final sub = flow.steps.listen(steps.add);

        final warning = flow.current as SetupInfo;
        expect(warning.isWarning, isTrue);
        expect(warning.body, contains('official app stops'));
        expect(warning.body, contains('no alarms'));
        expect(sensor.connectedTo, isNull, reason: 'nothing before consent');

        await flow.submit(const SetupContinue());
        expect(flow.current, isA<SetupCredentials>());
        await flow.submit(const SetupFieldsInput({}));
        expect(flow.current, isA<SetupScanSensor>());
        expect(sensor.connectedTo, isNull);

        await flow.submit(const SetupContinue());
        await pumpEventQueue();
        await sub.cancel();
        expect(steps.map((s) => s.runtimeType), [
          SetupInfo,
          SetupCredentials,
          SetupScanSensor,
          SetupSearching,
          SetupDone,
        ]);
        expect((await store.load())!.serial, testPairing.serial);
        expect((await source.status.first).state, SourceState.connected);
      });

      test('asks for LibreLinkUp when the account is not known', () async {
        accountKnown = false;
        addTearDown(() => accountKnown = true);
        source = build(paired: false);
        final flow = source.createSetupFlow();
        await flow.submit(const SetupContinue());
        await flow.submit(const SetupFieldsInput({}));
        expect((flow.current as SetupFailed).title, contains('LibreLinkUp'));

        accountKnown = true;
        await flow.submit(const SetupRetry());
        expect(flow.current, isA<SetupCredentials>());
        await flow.submit(const SetupFieldsInput({}));
        expect(flow.current, isA<SetupScanSensor>());
      });

      test('a typed receiver id is used and needs no LibreLinkUp', () async {
        accountKnown = false;
        addTearDown(() => accountKnown = true);
        source = build(paired: false);
        final flow = source.createSetupFlow();
        await flow.submit(const SetupContinue());
        await flow.submit(const SetupFieldsInput({'receiver_id': 'hello'}));
        expect(
          (flow.current as SetupCredentials).errorText,
          contains('not a Receiver ID'),
        );
        await flow.submit(
          const SetupFieldsInput({'receiver_id': ' 0x1a2b3c4d / 4d3c2b1a'}),
        );
        expect(flow.current, isA<SetupScanSensor>());
        await flow.submit(const SetupContinue());
        expect(flow.current, isA<SetupDone>());
        expect(pairer.receiverIds.last, 0x1a2b3c4d);

        final again = source.createSetupFlow();
        await again.submit(const SetupContinue());
        expect(
          (again.current as SetupCredentials).fields.single.initialValue,
          formatReceiverId(testPairing.receiverId),
        );
      });

      test('a sensor that refuses leads back to the receiver id', () async {
        source = build(paired: false);
        final flow = source.createSetupFlow();
        await flow.submit(const SetupContinue());
        await flow.submit(const SetupFieldsInput({}));
        pairer.fail = const SourceException(SourceErrorKind.authFailed);
        addTearDown(() => pairer.fail = null);
        await flow.submit(const SetupContinue());
        expect((flow.current as SetupFailed).body, contains('Receiver ID'));
        await flow.submit(const SetupRetry());
        expect(flow.current, isA<SetupCredentials>());
      });

      test('a failed scan can be retried', () async {
        source = build(paired: false);
        final flow = source.createSetupFlow();
        await flow.submit(const SetupContinue());
        await flow.submit(const SetupFieldsInput({}));
        pairer.fail = const SourceException(
          SourceErrorKind.sensorNotFound,
          'No sensor was read',
        );
        await flow.submit(const SetupContinue());
        final failed = flow.current as SetupFailed;
        expect(failed.kind, SourceErrorKind.sensorNotFound);
        expect(await store.load(), isNull);

        pairer.fail = null;
        await flow.submit(const SetupRetry());
        expect(flow.current, isA<SetupScanSensor>());
        await flow.submit(const SetupContinue());
        expect(flow.current, isA<SetupDone>());
      });

      test('a refused handshake fails setup with authFailed', () async {
        source = build(paired: false);
        authorizer.fail = const SourceException(SourceErrorKind.authFailed);
        final flow = source.createSetupFlow();
        await flow.submit(const SetupContinue());
        await flow.submit(const SetupFieldsInput({}));
        await flow.submit(const SetupContinue());
        expect((flow.current as SetupFailed).kind, SourceErrorKind.authFailed);
        expect((await source.status.first).error, SourceErrorKind.authFailed);
      });
    });
  });

  test('pairing keeps its fields when the sensor start is set', () {
    final p = testPairing.withSensorStart(DateTime.utc(2026));
    expect(p.blePin, Uint8List.fromList([1, 2, 3, 4]));
    expect(p.receiverId, testPairing.receiverId);
    expect(p.sensorStart, DateTime.utc(2026));
  });
}

const _day = Duration(days: 1);
