import 'dart:typed_data';

import 'package:source_libre3_ble/source_libre3_ble.dart';
import 'package:steady_core/steady_core.dart';
import 'package:test/test.dart';

/// A sensor on the NFC side, written from the protocol layout rather than
/// from the code under test.
final class FakeNfcSensor implements Libre3NfcReader, Libre3NfcTag {
  FakeNfcSensor({this.state = 0x03, this.startedWith});

  int state;

  /// The receiver id the sensor remembers. Null accepts any.
  int? startedWith;
  bool nfcOff = false;
  bool open = false;
  final commands = <(int, List<int>)>[];

  @override
  Future<T> scan<T>(Future<T> Function(Libre3NfcTag tag) body) async {
    if (nfcOff) {
      throw const SourceException(SourceErrorKind.unavailable, 'NFC is off');
    }
    open = true;
    try {
      return await body(this);
    } finally {
      open = false;
    }
  }

  @override
  Future<Uint8List> command(int code, [List<int> parameters = const []]) async {
    expect(open, isTrue, reason: 'command outside a scan');
    commands.add((code, List.of(parameters)));
    switch (code) {
      case 0xa1:
        final r = Uint8List(28);
        r[1] = 0xa5;
        r[9] = 0xb8; // 3000 minutes, little-endian
        r[10] = 0x0b;
        r.setRange(13, 17, [1, 4, 2, 30]);
        r[17] = state;
        r.setRange(18, 27, '0ABC12DEF'.codeUnits);
        return r;
      case 0xa0 || 0xa8:
        if (parameters.length != 10) return _error(0xa1);
        if ((code == 0xa0) != (state == 0x01)) return _error(0xb0);
        final id = ByteData.sublistView(Uint8List.fromList(parameters))
            .getUint32(4, Endian.little);
        if (startedWith != null && startedWith != id) return _error(0xb1);
        startedWith = id;
        state = 0x03;
        return Uint8List.fromList([
          0x00, 0xa5, 0x00,
          0x44, 0x33, 0x22, 0x11, 0x2a, 0xe4, // address, little-endian
          9, 8, 7, 6, // PIN
          ...parameters.sublist(0, 4),
          0, 0,
        ]);
    }
    return _error(0x0f);
  }

  Uint8List _error(int code) => Uint8List.fromList([0x01, code]);
}

void main() {
  final now = DateTime.utc(2026, 12, 2, 18, 30);
  const receiverId = 0x1f416d8d;

  NfcLibre3Pairer pairer(
    FakeNfcSensor sensor, {
    bool startNew = false,
    List<int> receiverIds = const [receiverId],
  }) => NfcLibre3Pairer(
    reader: sensor,
    clock: () => now,
    receiverIds: () async => receiverIds,
    startNewSensors: startNew,
  );

  Matcher fails(SourceErrorKind kind) =>
      throwsA(isA<SourceException>().having((e) => e.kind, 'kind', kind));

  test('takes over a running sensor with switch-receiver', () async {
    final sensor = FakeNfcSensor(startedWith: receiverId);
    final pairing = await pairer(sensor).pair();

    expect(pairing.serial, '0ABC12DEF');
    expect(pairing.bleAddress, 'E4:2A:11:22:33:44');
    expect(pairing.advertisedName, 'E42A11223344');
    expect(pairing.blePin, [9, 8, 7, 6]);
    expect(pairing.receiverId, receiverId);
    expect(sensor.commands.map((c) => c.$1), [0xa1, 0xa8]);
    expect(sensor.open, isFalse);

    // time, then receiver id, both little-endian, then the checksum.
    final body = sensor.commands.last.$2;
    final data = ByteData.sublistView(Uint8List.fromList(body));
    expect(
      data.getUint32(0, Endian.little),
      now.millisecondsSinceEpoch ~/ 1000,
    );
    expect(body.sublist(4, 8), [0x8d, 0x6d, 0x41, 0x1f]);
    expect(data.getUint16(8, Endian.little), abbottCrc16(body.sublist(0, 8)));
  });

  test('does not start a new sensor unless asked', () async {
    final sensor = FakeNfcSensor(state: 0x01);
    await expectLater(
      pairer(sensor).pair(),
      fails(SourceErrorKind.unavailable),
    );
    expect(sensor.commands.map((c) => c.$1), [0xa1]);
    expect(sensor.state, 0x01);
  });

  test('starts a new sensor when asked', () async {
    final sensor = FakeNfcSensor(state: 0x01);
    final pairing = await pairer(sensor, startNew: true).pair();
    expect(sensor.commands.map((c) => c.$1), [0xa1, 0xa0]);
    expect(pairing.receiverId, receiverId);
    expect(sensor.startedWith, receiverId);
  });

  test('tries each id until the sensor knows one', () async {
    final sensor = FakeNfcSensor(startedWith: receiverId);
    final pairing = await pairer(
      sensor,
      receiverIds: [0x8356f9c7, receiverId, 7],
    ).pair();
    expect(pairing.receiverId, receiverId);
    expect(sensor.commands.map((c) => c.$1), [0xa1, 0xa8, 0xa8]);
  });

  test('an id the person gave goes first, and is enough', () async {
    final sensor = FakeNfcSensor(startedWith: 0x1a2b3c4d);
    final pairing = await pairer(
      sensor,
      receiverIds: [receiverId],
    ).pair(receiverId: 0x1a2b3c4d);
    expect(pairing.receiverId, 0x1a2b3c4d);
    expect(sensor.commands.map((c) => c.$1), [0xa1, 0xa8]);

    final alone = FakeNfcSensor(startedWith: 0x1a2b3c4d);
    await pairer(alone, receiverIds: []).pair(receiverId: 0x1a2b3c4d);
    expect(alone.commands, hasLength(2));
  });

  test('without an id the sensor is not touched', () async {
    final sensor = FakeNfcSensor(startedWith: receiverId);
    await expectLater(
      pairer(sensor, receiverIds: []).pair(),
      fails(SourceErrorKind.authFailed),
    );
    expect(sensor.commands, isEmpty);
  });

  test('a sensor started by another app is an auth failure', () async {
    final sensor = FakeNfcSensor(startedWith: 0x8356f9c7);
    await expectLater(pairer(sensor).pair(), fails(SourceErrorKind.authFailed));
    expect(sensor.open, isFalse);
  });

  test('any other refusal is reported as unavailable', () async {
    final sensor = _RefusingSensor();
    await expectLater(
      pairer(sensor).pair(),
      fails(SourceErrorKind.unavailable),
    );
  });

  test('a tag that is not a Libre 3 is not found', () async {
    final sensor = _OtherTag();
    await expectLater(
      pairer(sensor).pair(),
      fails(SourceErrorKind.sensorNotFound),
    );
  });

  test('reader failures pass through', () async {
    final sensor = FakeNfcSensor()..nfcOff = true;
    await expectLater(
      pairer(sensor).pair(),
      fails(SourceErrorKind.unavailable),
    );
    expect(sensor.commands, isEmpty);
  });

  group('saved pairing', () {
    final full = Libre3Pairing(
      serial: '0ABC12DEF',
      bleAddress: 'E4:2A:11:22:33:44',
      blePin: Uint8List.fromList([9, 8, 7, 6]),
      receiverId: 0xfedcba98,
      sensorStart: DateTime.utc(2026, 11, 30, 10, 15),
      authKey: Uint8List.fromList(List.generate(16, (i) => 0xf0 + i)),
      credentialLabel: 'one',
    );

    test('round-trips through JSON', () {
      final back = Libre3Pairing.fromJson(full.toJson());
      expect(back.serial, full.serial);
      expect(back.bleAddress, full.bleAddress);
      expect(back.blePin, full.blePin);
      expect(back.receiverId, full.receiverId);
      expect(back.sensorStart, full.sensorStart);
      expect(back.sensorStart!.isUtc, isTrue);
      expect(back.authKey, full.authKey);
      expect(back.credentialLabel, 'one');
    });

    test('round-trips before the first handshake', () {
      final fresh = Libre3Pairing(
        serial: full.serial,
        bleAddress: full.bleAddress,
        blePin: full.blePin,
        receiverId: 1,
      );
      final json = fresh.toJson();
      expect(json.keys, ['serial', 'bleAddress', 'blePin', 'receiverId']);
      final back = Libre3Pairing.fromJson(json);
      expect(back.sensorStart, isNull);
      expect(back.authKey, isNull);
      expect(back.credentialLabel, isNull);
    });

    test('rejects anything else', () {
      expect(() => Libre3Pairing.fromJson({}), throwsFormatException);
      expect(
        () => Libre3Pairing.fromJson({...full.toJson(), 'blePin': 7}),
        throwsFormatException,
      );
      expect(
        () => Libre3Pairing.fromJson({...full.toJson(), 'blePin': 'zz'}),
        throwsFormatException,
      );
    });
  });
}

final class _RefusingSensor extends FakeNfcSensor {
  @override
  Future<Uint8List> command(int code, [List<int> parameters = const []]) async {
    if (code == 0xa1) return super.command(code, parameters);
    return Uint8List.fromList([0x01, 0xb2]);
  }
}

final class _OtherTag extends FakeNfcSensor {
  @override
  Future<Uint8List> command(int code, [List<int> parameters = const []]) async {
    return Uint8List.fromList([0x00, 0x01, 0x02]);
  }
}
