import 'dart:async';
import 'dart:typed_data';

import 'package:steady_core/steady_core.dart';

import '../ports.dart';
import '../protocol/data_plane.dart';

final testKeys = Libre3SessionKeys(
  kEnc: Uint8List.fromList(List.generate(16, (i) => 0xa0 + i)),
  ivEnc: Uint8List.fromList(List.generate(8, (i) => 0x10 + i)),
);

final testPairing = Libre3Pairing(
  serial: '0ABC12DEF',
  bleAddress: 'E4:2A:11:22:33:44',
  blePin: Uint8List.fromList([1, 2, 3, 4]),
  receiverId: 0x1f416d8d,
);

/// Plaintext of a realtime frame, built field by field from the layout.
Uint8List realtimePlaintext({
  required int lifeCount,
  required int currentWord,
  int rate = 0,
  int? historicalLifeCount,
  int historicalWord = 0x8000,
  int trend = 3,
}) {
  final p = ByteData(29);
  p.setUint16(0, lifeCount, Endian.little);
  p.setUint16(2, currentWord, Endian.little);
  p.setInt16(4, rate, Endian.little);
  p.setUint16(10, historicalLifeCount ?? 0, Endian.little);
  p.setUint16(12, historicalWord, Endian.little);
  p.setUint8(14, trend | 0x08);
  return p.buffer.asUint8List();
}

/// A sensor that has finished the handshake and speaks the encrypted data
/// plane, exactly as the protocol notes describe the wire format.
final class FakeLibre3Sensor implements Libre3BleTransport {
  FakeLibre3Sensor({Libre3SessionKeys? keys})
    : crypto = DataPlaneCrypto(keys ?? testKeys);

  final DataPlaneCrypto crypto;
  final _channels = {
    for (final c in Libre3Characteristic.values)
      c: StreamController<Uint8List>.broadcast(sync: true),
  };
  var _sequence = 0;
  String? connectedTo;
  SourceException? failConnect;
  var connects = 0;
  final _lost = StreamController<void>.broadcast();

  @override
  Stream<void> get linkLost => _lost.stream;

  /// Goes out of range.
  void drop() {
    connectedTo = null;
    _lost.add(null);
  }

  @override
  Future<void> connect(String bleAddress, {bool wait = false}) async {
    connects++;
    if (failConnect != null) throw failConnect!;
    connectedTo = bleAddress;
  }

  @override
  Stream<Uint8List> notifications(Libre3Characteristic characteristic) =>
      _channels[characteristic]!.stream;

  @override
  Future<void> write(Libre3Characteristic c, Uint8List value) async {}

  @override
  Future<void> disconnect() async => connectedTo = null;

  void notify(Libre3Characteristic c, List<int> bytes) =>
      _channels[c]!.add(Uint8List.fromList(bytes));

  /// Sends one minute's reading the way a sensor does: 15 bytes, then 20.
  void sendMinute(
    int lifeCount,
    int mgdl, {
    int trend = 3,
    PacketKind kind = PacketKind.glucoseData,
  }) {
    // The history record trails the live value by 17 minutes and exists
    // only on 5-minute boundaries.
    final historic = lifeCount - 17 - (lifeCount - 17) % 5;
    sendRealtime(
      realtimePlaintext(
        lifeCount: lifeCount,
        currentWord: mgdl,
        historicalLifeCount: historic,
        historicalWord: mgdl - 1,
        trend: trend,
      ),
      kind: kind,
    );
  }

  void sendRealtime(
    Uint8List plaintext, {
    PacketKind kind = PacketKind.glucoseData,
  }) {
    final frame = crypto.encrypt(plaintext, sequence: _sequence++, kind: kind);
    notify(Libre3Characteristic.glucoseData, frame.sublist(0, 15));
    notify(Libre3Characteristic.glucoseData, frame.sublist(15));
  }

  void sendPatchStatus({int errorData = 0, int state = 4, int life = 100}) {
    final p = ByteData(12)
      ..setUint16(2, errorData, Endian.little)
      ..setUint8(7, state)
      ..setUint16(8, life, Endian.little);
    notify(
      Libre3Characteristic.patchStatus,
      crypto.encrypt(
        p.buffer.asUint8List(),
        sequence: _sequence++,
        kind: PacketKind.patchStatus,
      ),
    );
  }

  void sendHistoryPage(int startLifeCount, List<int> words) {
    final p = ByteData(14)..setUint16(0, startLifeCount, Endian.little);
    for (var i = 0; i < 6; i++) {
      p.setUint16(2 + i * 2, words[i], Endian.little);
    }
    notify(
      Libre3Characteristic.historicData,
      crypto.encrypt(
        p.buffer.asUint8List(),
        sequence: _sequence++,
        kind: PacketKind.historicData,
      ),
    );
  }
}

final class FakeAuthorizer implements Libre3Authorizer {
  FakeAuthorizer({Libre3SessionKeys? keys}) : keys = keys ?? testKeys;

  final Libre3SessionKeys keys;
  SourceException? fail;
  var attempts = 0;

  @override
  Future<Libre3Authorization> authorize(
    Libre3BleTransport transport,
    Libre3Pairing pairing,
  ) async {
    attempts++;
    if (fail != null) throw fail!;
    return Libre3Authorization(keys: keys);
  }
}

final class FakePairer implements Libre3Pairer {
  SourceException? fail;

  /// The receiver id given with each scan, null for none.
  final receiverIds = <int?>[];

  @override
  Future<Libre3Pairing> pair({int? receiverId}) async {
    receiverIds.add(receiverId);
    if (fail != null) throw fail!;
    return testPairing;
  }
}
