import 'dart:typed_data';

import 'package:source_libre3_ble/source_libre3_ble.dart';
import 'package:source_libre3_ble/testing.dart';
import 'package:source_libre3_ble/src/protocol/bytes.dart';
import 'package:test/test.dart';

void main() {
  group('AES-CCM', () {
    test('NIST SP 800-38C example 1 (7-byte nonce, 4-byte tag)', () {
      final key = unhex('404142434445464748494a4b4c4d4e4f');
      final nonce = unhex('10111213141516');
      final aad = unhex('0001020304050607');
      final sealed = ccmEncrypt(
        key: key,
        nonce: nonce,
        plaintext: unhex('20212223'),
        associatedData: aad,
      );
      expect(hex(sealed), '7162015b4dac255d');
      expect(
        hex(
          ccmDecrypt(
            key: key,
            nonce: nonce,
            ciphertextAndTag: sealed,
            associatedData: aad,
          )!,
        ),
        '20212223',
      );
    });

    test('RFC 3610 packet vector 1 (13-byte nonce, 8-byte tag)', () {
      final sealed = ccmEncrypt(
        key: unhex('c0c1c2c3c4c5c6c7c8c9cacbcccdcecf'),
        nonce: unhex('00000003020100a0a1a2a3a4a5'),
        plaintext: unhex('08090a0b0c0d0e0f101112131415161718191a1b1c1d1e'),
        associatedData: unhex('0001020304050607'),
        tagLength: 8,
      );
      expect(
        hex(sealed),
        '588c979a61c663d2f066d0c2c0f989806d5f6b61dac384'
        '17e8d12cfdf926e0',
      );
    });

    test('a changed byte fails the tag instead of returning garbage', () {
      final key = Uint8List(16), nonce = Uint8List(13);
      final sealed = ccmEncrypt(
        key: key,
        nonce: nonce,
        plaintext: Uint8List.fromList([1, 2, 3]),
      );
      sealed[0] ^= 1;
      expect(
        ccmDecrypt(key: key, nonce: nonce, ciphertextAndTag: sealed),
        isNull,
      );
      expect(
        ccmDecrypt(key: key, nonce: nonce, ciphertextAndTag: Uint8List(2)),
        isNull,
      );
    });
  });

  group('receiver id', () {
    // Published vectors for the documented sample account.
    const account = '2977dec2-492a-11ea-9702-0242ac110002';

    test('FreeStyle Libre 3 fold', () {
      final id = receiverIdFor(account, ReceiverIdDerivation.freeStyleLibre3);
      expect(id, 0x1f416d8d);
      expect(hex(u32leBytes(id)), '8d6d411f');
    });

    test('Libre by Abbott fold', () {
      final id = receiverIdFor(account, ReceiverIdDerivation.libreByAbbott);
      expect(id, 0x8356f9c7);
      expect(hex(u32leBytes(id)), 'c7f95683');
    });

    test('ignores the case of the account id', () {
      expect(
        receiverIdFor(
          account.toUpperCase(),
          ReceiverIdDerivation.freeStyleLibre3,
        ),
        0x1f416d8d,
      );
    });
  });

  group('fragments', () {
    test('a 54-byte Phase 5 message becomes three offset-tagged writes', () {
      final writes = fragmentWrite(List.generate(54, (i) => i));
      expect(writes, hasLength(3));
      expect(writes.map((w) => w.length), [20, 20, 20]);
      expect(writes[0].sublist(0, 3), [0, 0, 0]);
      expect(writes[1].sublist(0, 3), [18, 0, 18]);
      expect(writes[2].sublist(0, 3), [36, 0, 36]);
    });

    test('a short tail keeps its real length', () {
      final writes = fragmentWrite(List.filled(20, 7));
      expect(writes.map((w) => w.length), [20, 4]);
    });

    test('notifications are joined in sequence', () {
      final message = List.generate(67, (i) => i);
      final assembler = NotificationAssembler(67);
      Uint8List? out;
      var sequence = 0;
      for (var i = 0; i < 67; i += 19) {
        out = assembler.add([
          sequence++,
          ...message.sublist(i, i + 19 > 67 ? 67 : i + 19),
        ]);
      }
      expect(out, message);
    });

    test('a missing fragment is an error, not a wrong message', () {
      final assembler = NotificationAssembler(40)
        ..add([0, ...List.filled(19, 1)]);
      expect(
        () => assembler.add([2, ...List.filled(19, 1)]),
        throwsFormatException,
      );
    });
  });

  group('NFC', () {
    test('activation body is time, receiver id and checksum', () {
      final body = activationBody(
        time: DateTime.utc(2026, 11, 30, 8),
        receiverId: 0x1f416d8d,
      );
      expect(body, hasLength(10));
      expect(
        u16le(body, 0) | (u16le(body, 2) << 16),
        DateTime.utc(2026, 11, 30, 8).millisecondsSinceEpoch ~/ 1000,
      );
      expect(hex(body.sublist(4, 8)), '8d6d411f');
      expect(u16le(body, 8), abbottCrc16(body.sublist(0, 8)));
    });

    test('checksum reacts to every byte', () {
      final a = abbottCrc16([1, 2, 3, 4]);
      expect(abbottCrc16([1, 2, 3, 5]), isNot(a));
      expect(abbottCrc16([2, 2, 3, 4]), isNot(a));
      expect(a, inInclusiveRange(0, 0xffff));
    });

    test('activation response gives the address and the PIN', () {
      final r = Libre3ActivationResponse.parse(
        unhex('00a500 443322112ae4 0a0b0c0d 00000000 0000'),
      );
      expect(r.bleAddress, 'E4:2A:11:22:33:44');
      expect(r.blePin, [0x0a, 0x0b, 0x0c, 0x0d]);
      expect(
        () => Libre3ActivationResponse.parse([0, 0xb1]),
        throwsFormatException,
      );
    });

    test('patch info gives serial, state and firmware', () {
      final r = Uint8List(28)
        ..[1] = 0xa5
        ..[9] = 0x2c
        ..[10] = 0x01
        ..setRange(13, 17, [1, 4, 2, 30])
        ..[17] = 0x01
        ..setRange(18, 27, '0ABC12DEF'.codeUnits);
      final info = Libre3PatchInfo.parse(r);
      expect(info.serial, '0ABC12DEF');
      expect(info.firmware, '1.4.2.30');
      expect(info.lifeCountMinutes, 300);
      expect(info.isNew, isTrue);
    });
  });

  group('data plane', () {
    final crypto = DataPlaneCrypto(testKeys);

    test('a frame is ciphertext, 4-byte tag and the sequence', () {
      final frame = crypto.encrypt(
        List.filled(29, 0x55),
        sequence: 0x1234,
        kind: PacketKind.glucoseData,
      );
      expect(frame, hasLength(35));
      expect(frame.sublist(33), [0x34, 0x12]);
      expect(
        crypto.decrypt(frame, preferred: PacketKind.glucoseData),
        List.filled(29, 0x55),
      );
    });

    test('the nonce is sequence, descriptor and ivEnc', () {
      final frame = crypto.encrypt(
        [1, 2, 3],
        sequence: 7,
        kind: PacketKind.patchStatus,
      );
      final byHand = ccmDecrypt(
        key: testKeys.kEnc,
        nonce: concat([
          [7, 0],
          [0x00, 0x00, 0xf0],
          testKeys.ivEnc,
        ]),
        ciphertextAndTag: frame.sublist(0, frame.length - 2),
      );
      expect(byHand, [1, 2, 3]);
    });

    test('falls back to the other descriptors', () {
      final frame = crypto.encrypt([9], sequence: 1, kind: PacketKind.kind6);
      expect(crypto.decrypt(frame, preferred: PacketKind.glucoseData), [9]);
    });

    test('other keys, a changed sequence or a short frame give null', () {
      final frame = crypto.encrypt(
        [9, 9],
        sequence: 1,
        kind: PacketKind.glucoseData,
      );
      final other = DataPlaneCrypto(
        Libre3SessionKeys(kEnc: Uint8List(16), ivEnc: Uint8List(8)),
      );
      expect(other.decrypt(frame, preferred: PacketKind.glucoseData), isNull);
      frame[frame.length - 2] ^= 1;
      expect(crypto.decrypt(frame, preferred: PacketKind.glucoseData), isNull);
      expect(crypto.decrypt([1, 2], preferred: PacketKind.kind0), isNull);
    });
  });

  group('handshake messages', () {
    final key = Uint8List.fromList(List.generate(16, (i) => i));
    final challenge = Libre3Challenge.parse(List.generate(23, (i) => 0x30 + i));
    final r2 = Uint8List.fromList(List.generate(16, (i) => 0x70 + i));

    test('Phase 5 is 54 bytes: sealed R1, R2 and PIN, then zeros', () {
      final message = buildPhase5(
        key: key,
        challenge: challenge,
        r2: r2,
        blePin: testPairing.blePin,
      );
      expect(message, hasLength(54));
      expect(message.sublist(40), List.filled(14, 0));
      expect(
        ccmDecrypt(
          key: key,
          nonce: challenge.nonce,
          ciphertextAndTag: message.sublist(0, 40),
        ),
        [...challenge.r1, ...r2, 1, 2, 3, 4],
      );
    });

    Uint8List phase6({Uint8List? echoR2}) {
      final nonce = Uint8List.fromList([9, 8, 7, 6, 5, 4, 3]);
      return concat([
        ccmEncrypt(
          key: key,
          nonce: nonce,
          plaintext: concat([
            echoR2 ?? r2,
            challenge.r1,
            testKeys.kEnc,
            testKeys.ivEnc,
          ]),
        ),
        nonce,
      ]);
    }

    test('Phase 6 yields the session keys', () {
      final keys = parsePhase6(
        key: key,
        message: phase6(),
        challenge: challenge,
        r2: r2,
      )!;
      expect(keys.kEnc, testKeys.kEnc);
      expect(keys.ivEnc, testKeys.ivEnc);
    });

    test('Phase 6 is refused when R2 is not echoed or the key is wrong', () {
      expect(
        parsePhase6(
          key: key,
          message: phase6(echoR2: Uint8List(16)),
          challenge: challenge,
          r2: r2,
        ),
        isNull,
      );
      expect(
        parsePhase6(
          key: Uint8List(16),
          message: phase6(),
          challenge: challenge,
          r2: r2,
        ),
        isNull,
      );
    });
  });

  group('records', () {
    test('realtime frame fields sit at the documented offsets', () {
      final p = Uint8List(29)
        ..setRange(0, 2, [0x10, 0x27]) // minute 10000
        ..setRange(2, 4, [0x7b, 0x00]) // 123 mg/dL, OK
        ..setRange(4, 6, [0x6a, 0xff]) // -1.50 mg/dL per minute
        ..setRange(10, 12, [0xff, 0x26]) // minute 9983
        ..setRange(12, 14, [0x76, 0x00]) // 118 mg/dL
        ..[14] = 0x0a; // falling, actionable
      final frame = RealtimeGlucose.parse(p);
      expect(frame.lifeCount, 10000);
      expect(frame.currentMgdl, 123);
      expect(frame.rateOfChange, -1.5);
      expect(frame.historicalLifeCount, 9983);
      expect(frame.historical.displayMgdl, 118);
      expect(frame.trend.toString(), 'Trend.falling');
      expect(frame.actionable, isTrue);
      expect(() => RealtimeGlucose.parse([1, 2]), throwsFormatException);
    });

    test('values outside the display range are pinned or dropped', () {
      expect(const PackedGlucose(20).displayMgdl, 39);
      expect(const PackedGlucose(39).displayMgdl, 39);
      expect(const PackedGlucose(501).displayMgdl, 501);
      expect(const PackedGlucose(700).displayMgdl, 501);
      expect(const PackedGlucose(0).displayMgdl, isNull);
      expect(const PackedGlucose(1000).displayMgdl, isNull);
      expect(const PackedGlucose(0x8000 | 120).displayMgdl, isNull);
    });

    test('a sensor condition other than OK hides the current value', () {
      final p = realtimePlaintext(lifeCount: 500, currentWord: 0x2000 | 120);
      expect(RealtimeGlucose.parse(p).currentMgdl, isNull);
    });

    test('patch status knows when the sensor has ended', () {
      PatchStatus status(int error, int state) => PatchStatus.parse(
        Uint8List(12)
          ..[2] = error
          ..[7] = state
          ..[8] = 0x10
          ..[9] = 0x27,
      );
      expect(status(0, 4).ended, isFalse);
      expect(status(0, 4).currentLifeCount, 10000);
      expect(status(5, 5).ended, isTrue);
      expect(status(6, 6).ended, isTrue);
      expect(status(0, 8).ended, isTrue);
    });

    test('a history page is six records five minutes apart', () {
      final page = HistoricalPage.parse(
        unhex('e803 6400 6500 6600 6700 6800 0080'),
      );
      expect(page.startLifeCount, 1000);
      expect(page.lifeCountAt(5), 1025);
      expect(page.values.map((v) => v.displayMgdl), [
        100,
        101,
        102,
        103,
        104,
        null,
      ]);
    });

    test('backfill command', () {
      expect(hex(historicalBackfillCommand(1000)), '010000e8030000');
    });
  });
}
