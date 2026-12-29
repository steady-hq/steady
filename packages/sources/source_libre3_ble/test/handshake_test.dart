import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:source_libre3_ble/source_libre3_ble.dart';
import 'package:source_libre3_ble/testing.dart';
import 'package:source_libre3_ble/src/protocol/bytes.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:test/test.dart';

import 'support/fake_handshake_sensor.dart';

void main() {
  group('P-256', () {
    // RFC 5903 section 8.1.
    final i = unhex(
      'c88f01f510d9ac3f70a292daa2316de544e9aab8afe84049c62a9c57862d1433',
    );
    final gi = unhex(
      '04dad0b65394221cf9b051e1feca5787d098dfe637fc90b9ef945d0c3772581180'
      '5271a0461cdb8252d61f1c456fa3e59ab1f45b33accf5f58389e0577b8990bb3',
    );
    final r = unhex(
      'c6ef9c5d78ae012a011164acb397ce2088685d8f06bf9be0b283ab46476bee53',
    );
    final gr = unhex(
      '04d12dfb5289c8d4f81208b70270398c342296970a0bccb74c736fc7554494bf63'
      '56fbf3ca366cc23e8157854c13c58d6aac23f046ada30f8353e74f33039872ab',
    );
    const shared =
        'd6840f6b42f6edafd13116e0e12565202fef8e9ece7dce03812464d04b9442de';

    test('public key and ECDH match RFC 5903', () {
      expect(hex(P256.publicKey(i)), hex(gi));
      expect(hex(P256.publicKey(r)), hex(gr));
      expect(hex(P256.sharedSecret(i, gr)), shared);
      expect(hex(P256.sharedSecret(r, gi)), shared);
    });

    test('ECDSA verify matches RFC 6979 A.2.5 and rejects changes', () {
      final key = unhex(
        '0460fed4ba255a9d31c961eb74c6356d68c049b8923b61fa6ce669622e60f29fb6'
        '7903fe1008b8bc99a41ae9e95628bc64f2f1b20c2d7e9f5177a3c294d4462299',
      );
      final signature = unhex(
        'efd48b2aacb6a8fd1140dd9cd45e81d69d2c877b56aaf991c34d0ea84eaf3716'
        'f7cb1c942d657c41d436c7a1b6e29f65f3e900dbb9aff4064dc4ab2f843acda8',
      );
      final message = Uint8List.fromList(utf8.encode('sample'));
      expect(
        P256.verify(publicKey: key, message: message, signature: signature),
        isTrue,
      );
      expect(
        P256.verify(
          publicKey: key,
          message: Uint8List.fromList(utf8.encode('simple')),
          signature: signature,
        ),
        isFalse,
      );
      expect(
        P256.verify(publicKey: key, message: message, signature: Uint8List(10)),
        isFalse,
      );
    });

    test('a point that is not on the curve is refused', () {
      final bad = Uint8List.fromList(gr)..[64] ^= 1;
      expect(() => P256.sharedSecret(i, bad), throwsFormatException);
      expect(() => P256.sharedSecret(i, Uint8List(65)), throwsFormatException);
      expect(() => P256.sharedSecret(Uint8List(32), gr), throwsFormatException);
    });

    test('new private keys are valid and differ', () {
      final random = Random(1);
      final a = P256.newPrivateKey(random), b = P256.newPrivateKey(random);
      expect(hex(a), isNot(hex(b)));
      expect(P256.publicKey(a), hasLength(65));
    });
  });

  group('certificates', () {
    test('the bundled sensor signing keys are P-256 points', () {
      final key = P256.newPrivateKey(Random(2));
      for (final signingKey in libre3PatchSigningKeys) {
        expect(P256.sharedSecret(key, unhex(signingKey)), hasLength(32));
      }
    });

    test('a credential must own the key in its certificate', () {
      final random = Random(3);
      final good = testCredential('a', random);
      expect(
        () => Libre3AppCredential(
          label: 'b',
          privateKey: P256.newPrivateKey(random),
          certificate: good.certificate,
        ),
        throwsFormatException,
      );
      expect(
        () => Libre3AppCredential(
          label: 'c',
          privateKey: good.privateKey,
          certificate: Uint8List(10),
        ),
        throwsFormatException,
      );
    });

    test('credentials load from the JSON file format', () {
      final c = testCredential('prod', Random(4));
      final list = Libre3AppCredential.listFromJson(
        jsonEncode({
          'format': 1,
          'curve': 'P-256',
          'identities': [
            {
              'label': 'prod',
              'privateKeyHex': hex(c.privateKey),
              'certificateHex': hex(c.certificate),
            },
          ],
        }),
      );
      expect(list.single.label, 'prod');
      expect(hex(list.single.publicKey), hex(c.publicKey));
      expect(
        () => Libre3AppCredential.listFromJson('{"format":2}'),
        throwsFormatException,
      );
      expect(
        () => Libre3AppCredential.listFromJson(
          '{"format":1,"curve":"P-256","identities":[{"label":"x"}]}',
        ),
        throwsFormatException,
      );
    });

    test('both sides derive the same handshake key', () {
      final random = Random(5);
      final app = testCredential('a', random);
      final phoneEph = P256.newPrivateKey(random);
      final sensorEph = P256.newPrivateKey(random);
      final sensorStatic = P256.newPrivateKey(random);
      final key = app.authKey(
        phoneEphemeralPrivate: phoneEph,
        sensorEphemeralPublic: P256.publicKey(sensorEph),
        sensorStaticPublic: P256.publicKey(sensorStatic),
      );
      expect(key, hasLength(16));
      // A different sensor static key gives a different handshake key.
      expect(
        hex(
          app.authKey(
            phoneEphemeralPrivate: phoneEph,
            sensorEphemeralPublic: P256.publicKey(sensorEph),
            sensorStaticPublic: P256.publicKey(sensorEph),
          ),
        ),
        isNot(hex(key)),
      );
    });
  });

  group('Libre3Handshake', () {
    late Random random;
    late FakeHandshakeSensor sensor;
    late Libre3AppCredential credential;
    late FixedCredentials credentials;
    late List<String> log;

    Libre3Handshake handshake({Iterable<Uint8List>? signingKeys}) =>
        Libre3Handshake(
          credentials: credentials,
          random: random,
          sensorSigningKeys: signingKeys ?? [sensor.signingPublicKey],
          stepTimeout: const Duration(milliseconds: 50),
          log: log.add,
        );

    setUp(() {
      random = Random(42);
      credential = testCredential('prod', random);
      credentials = FixedCredentials([credential]);
      sensor = FakeHandshakeSensor(random: random, blePin: testPairing.blePin);
      log = [];
    });

    test('a first pairing runs the full exchange and yields keys', () async {
      await sensor.connect(testPairing.bleAddress);
      final result = await handshake().authorize(sensor, testPairing);
      expect(sensor.commands, [0x01, 0x02, 0x03, 0x09, 0x0d, 0x0e, 0x11, 0x08]);
      expect(result.keys.kEnc, testKeys.kEnc);
      expect(result.keys.ivEnc, testKeys.ivEnc);
      expect(result.authKey, hasLength(16));
      expect(result.credentialLabel, 'prod');
      expect(sensor.authorized, isTrue);
    });

    test('a paired sensor reconnects with challenge and reply only', () async {
      await sensor.connect(testPairing.bleAddress);
      final first = await handshake().authorize(sensor, testPairing);
      sensor.commands.clear();
      final again = await handshake().authorize(
        sensor,
        testPairing.withAuthorization(first),
      );
      expect(sensor.commands, [0x11, 0x08]);
      expect(again.keys.kEnc, testKeys.kEnc);
      expect(again.authKey, isNull, reason: 'the saved key is still good');
    });

    test('a refused short reconnect falls back to the full one', () async {
      await sensor.connect(testPairing.bleAddress);
      final first = await handshake().authorize(sensor, testPairing);
      sensor
        ..forgetAuthKey()
        ..commands.clear();
      final connectsBefore = sensor.connects;
      final again = await handshake().authorize(
        sensor,
        testPairing.withAuthorization(first),
      );
      expect(sensor.connects, connectsBefore + 1);
      expect(sensor.commands.first, 0x11);
      expect(sensor.commands.sublist(1).first, 0x01);
      expect(again.authKey, isNotNull);
      expect(hex(again.authKey!), isNot(hex(first.authKey!)));
    });

    test('a wrong PIN is refused by the sensor', () async {
      await sensor.connect(testPairing.bleAddress);
      final wrongPin = Libre3Pairing(
        serial: testPairing.serial,
        bleAddress: testPairing.bleAddress,
        blePin: Uint8List.fromList([9, 9, 9, 9]),
        receiverId: testPairing.receiverId,
      );
      await expectLater(
        handshake().authorize(sensor, wrongPin),
        throwsA(
          isA<SourceException>().having(
            (e) => e.kind,
            'kind',
            SourceErrorKind.authFailed,
          ),
        ),
      );
      expect(sensor.authorized, isFalse);
    });

    test('a certificate from an unknown signer stops the pairing', () async {
      await sensor.connect(testPairing.bleAddress);
      await expectLater(
        handshake(signingKeys: libre3PatchSigningKeys.map(unhex))
            .authorize(sensor, testPairing),
        throwsA(isA<SourceException>()),
      );
      expect(sensor.commands, isNot(contains(0x0d)));
    });

    test('the next credential is tried on a fresh connection', () async {
      final other = testCredential('other', random);
      credentials.credentials = [other, credential];
      sensor = FakeHandshakeSensor(
        random: random,
        blePin: testPairing.blePin,
        acceptedAppKeys: {hex(credential.publicKey)},
      );
      await sensor.connect(testPairing.bleAddress);
      final result = await handshake().authorize(sensor, testPairing);
      expect(result.credentialLabel, 'prod');
      expect(sensor.connects, 2);
      expect(log.single, contains('"other" not accepted'));
    });

    test('the credential used at pairing is tried first', () async {
      credentials.credentials = [testCredential('other', random), credential];
      await sensor.connect(testPairing.bleAddress);
      final paired = Libre3Pairing(
        serial: testPairing.serial,
        bleAddress: testPairing.bleAddress,
        blePin: testPairing.blePin,
        receiverId: testPairing.receiverId,
        credentialLabel: 'prod',
      );
      final result = await handshake().authorize(sensor, paired);
      expect(result.credentialLabel, 'prod');
      expect(sensor.connects, 1);
    });

    test('silence or no credential is authFailed, not a hang', () async {
      await sensor.connect(testPairing.bleAddress);
      sensor.silentAfter = 0x09;
      await expectLater(
        handshake().authorize(sensor, testPairing),
        throwsA(isA<SourceException>()),
      );
      credentials.credentials = [];
      await expectLater(
        handshake().authorize(sensor, testPairing),
        throwsA(isA<SourceException>()),
      );
    });

    test('a malformed sensor certificate is authFailed', () async {
      sensor.certificate = Uint8List(140);
      await sensor.connect(testPairing.bleAddress);
      await expectLater(
        handshake().authorize(sensor, testPairing),
        throwsA(isA<SourceException>()),
      );
    });
  });

  test(
    'pair, read, restart and read again through the real handshake',
    () async {
      final random = Random(7);
      final sensor = FakeHandshakeSensor(
        random: random,
        blePin: testPairing.blePin,
      );
      final store = InMemoryLibre3PairingStore();
      final now = DateTime.utc(2026, 12, 2, 12);
      Libre3BleSource build() => Libre3BleSource(
        transport: sensor,
        authorizer: Libre3Handshake(
          credentials: FixedCredentials([testCredential('prod', Random(8))]),
          random: random,
          sensorSigningKeys: [sensor.signingPublicKey],
          stepTimeout: const Duration(milliseconds: 50),
        ),
        pairer: FakePairer(),
        store: store,
        clock: FakeClock(now).call,
      );

      var source = build();
      final flow = source.createSetupFlow();
      await flow.submit(const SetupContinue());
      await flow.submit(const SetupFieldsInput({}));
      await flow.submit(const SetupContinue());
      expect(flow.current, isA<SetupDone>());
      expect((await store.load())!.authKey, hasLength(16));
      sensor.sendMinute(3000, 131);
      expect((await source.fetch(now, now.add(_hour))).single.mgdl, 131);
      await source.dispose();

      // A new app launch: no scan, short reconnect with the saved key.
      sensor.commands.clear();
      source = build();
      await source.start();
      expect(sensor.commands, [0x11, 0x08]);
      expect((await source.status.first).state, SourceState.connected);
      sensor.sendMinute(3001, 133);
      expect((await source.fetch(now, now.add(_hour))).single.mgdl, 133);
      await source.dispose();
    },
  );
}

const _hour = Duration(hours: 1);
