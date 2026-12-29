import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';
import 'package:source_libre3_ble/source_libre3_ble.dart';
import 'package:source_libre3_ble/testing.dart';
import 'package:source_libre3_ble/src/protocol/bytes.dart';

BigInt _int(List<int> b) =>
    b.fold(BigInt.zero, (v, e) => (v << 8) | BigInt.from(e));

Uint8List _bytes(BigInt v) => Uint8List.fromList([
  for (var i = 31; i >= 0; i--) ((v >> (8 * i)) & BigInt.from(0xff)).toInt(),
]);

/// Signs like Abbott's patch-signing key does, with a test key.
Uint8List signP256(Uint8List privateKey, Uint8List message, Random random) {
  final params = ECCurve_secp256r1();
  final signer = ECDSASigner(SHA256Digest())
    ..init(
      true,
      ParametersWithRandom(
        PrivateKeyParameter<ECPrivateKey>(
          ECPrivateKey(_int(privateKey), params),
        ),
        FortunaRandom()..seed(
          KeyParameter(
            Uint8List.fromList(List.generate(32, (_) => random.nextInt(256))),
          ),
        ),
      ),
    );
  final sig = signer.generateSignature(message) as ECSignature;
  return concat([_bytes(sig.r), _bytes(sig.s)]);
}

/// A test app credential with a made-up certificate around a real key pair.
Libre3AppCredential testCredential(String label, Random random) {
  final key = P256.newPrivateKey(random);
  return Libre3AppCredential(
    label: label,
    privateKey: key,
    certificate: concat([
      [0x03, 0x03],
      Uint8List(31),
      P256.publicKey(key),
      Uint8List(64),
    ]),
  );
}

final class FixedCredentials implements Libre3CredentialSource {
  FixedCredentials(this.credentials);

  List<Libre3AppCredential> credentials;

  @override
  Future<List<Libre3AppCredential>> load() async => credentials;
}

/// The sensor's side of the security handshake, written from the protocol
/// notes independently of `Libre3Handshake`, plus the data plane of
/// [FakeLibre3Sensor] once authorized.
final class FakeHandshakeSensor implements Libre3BleTransport {
  FakeHandshakeSensor({
    required this.random,
    required this._blePin,
    Set<String>? acceptedAppKeys,
  }) : _accepted = acceptedAppKeys {
    signingKey = P256.newPrivateKey(random);
    _staticKey = P256.newPrivateKey(random);
    final head = concat([
      [0x01],
      Uint8List(10),
      P256.publicKey(_staticKey),
    ]);
    certificate = concat([head, signP256(signingKey, head, random)]);
  }

  final Random random;
  final Uint8List _blePin;

  /// Hex public keys of the apps this sensor accepts; null accepts any.
  final Set<String>? _accepted;
  late final Uint8List signingKey;
  late final Uint8List _staticKey;
  late Uint8List certificate;

  final sessionKeys = testKeys;
  final commands = <int>[];
  var connects = 0;
  var authorized = false;

  /// Makes the sensor stay silent after this command, like a dropped link.
  int? silentAfter;

  Uint8List get signingPublicKey => P256.publicKey(signingKey);

  final _channels = {
    for (final c in Libre3Characteristic.values)
      c: StreamController<Uint8List>.broadcast(sync: true),
  };
  final _written = <Libre3Characteristic, BytesBuilder>{};
  Uint8List? _appStatic, _phoneEphemeral, _ephemeralKey, _authKey, _r1, _nonce;

  @override
  Stream<void> get linkLost => const Stream.empty();

  @override
  Future<void> connect(String bleAddress, {bool wait = false}) async {
    connects++;
    _written.clear();
    _appStatic = _phoneEphemeral = _ephemeralKey = _r1 = _nonce = null;
    authorized = false;
  }

  @override
  Future<void> disconnect() async {}

  @override
  Stream<Uint8List> notifications(Libre3Characteristic c) =>
      _channels[c]!.stream;

  void _notify(Libre3Characteristic c, List<int> bytes) =>
      scheduleMicrotask(() => _channels[c]!.add(Uint8List.fromList(bytes)));

  void _sendMessage(Libre3Characteristic c, List<int> message) {
    var sequence = 0;
    for (var i = 0; i < message.length; i += 19) {
      _notify(c, [
        sequence++,
        ...message.sublist(i, min(i + 19, message.length)),
      ]);
    }
  }

  Uint8List _take(Libre3Characteristic c) =>
      (_written.remove(c) ?? BytesBuilder()).takeBytes();

  @override
  Future<void> write(Libre3Characteristic c, Uint8List value) async {
    if (c != Libre3Characteristic.secCommandResponse) {
      final buffer = _written.putIfAbsent(c, BytesBuilder.new);
      if (u16le(value, 0) != buffer.length) {
        throw StateError('fragment offset ${u16le(value, 0)} out of order');
      }
      buffer.add(value.sublist(2));
      return;
    }
    final command = value.single;
    commands.add(command);
    if (silentAfter != null && commands.contains(silentAfter)) return;
    void answer(int code) => _notify(c, [code, 0x00]);
    switch (command) {
      case 0x03:
        final cert = _take(Libre3Characteristic.secCertData);
        if (cert.length != 162) return;
        final appKey = cert.sublist(33, 98);
        if (_accepted != null && !_accepted.contains(hex(appKey))) return;
        _appStatic = appKey;
        answer(0x04);
      case 0x09:
        answer(0x0a);
        _sendMessage(Libre3Characteristic.secCertData, certificate);
      case 0x0e:
        final written = _take(Libre3Characteristic.secCertData);
        if (written.length != 72 || _appStatic == null) return;
        _phoneEphemeral = written.sublist(0, 65);
        _ephemeralKey = P256.newPrivateKey(random);
        // The sensor's view of the same two shared secrets.
        final ze = P256.sharedSecret(_ephemeralKey!, _phoneEphemeral!);
        final zs = P256.sharedSecret(_staticKey, _appStatic!);
        _authKey = SHA256Digest()
            .process(
              concat([
                [0, 0, 0, 1],
                ze,
                zs,
              ]),
            )
            .sublist(0, 16);
        answer(0x0f);
        _sendMessage(
          Libre3Characteristic.secCertData,
          P256.publicKey(_ephemeralKey!),
        );
      case 0x11:
        if (_authKey == null) return;
        _r1 = _randomBytes(16);
        _nonce = _randomBytes(7);
        answer(0x08);
        _sendMessage(Libre3Characteristic.secChallengeData, [
          ..._r1!,
          ..._nonce!,
        ]);
      case 0x08:
        final phase5 = _take(Libre3Characteristic.secChallengeData);
        if (phase5.length != 54 || _r1 == null) return;
        final plain = ccmDecrypt(
          key: _authKey!,
          nonce: _nonce!,
          ciphertextAndTag: phase5.sublist(0, 40),
        );
        if (plain == null ||
            hex(plain.sublist(0, 16)) != hex(_r1!) ||
            hex(plain.sublist(32)) != hex(_blePin)) {
          return;
        }
        final replyNonce = _randomBytes(7);
        answer(0x08);
        _sendMessage(
          Libre3Characteristic.secChallengeData,
          concat([
            ccmEncrypt(
              key: _authKey!,
              nonce: replyNonce,
              plaintext: concat([
                plain.sublist(16, 32),
                _r1!,
                sessionKeys.kEnc,
                sessionKeys.ivEnc,
              ]),
            ),
            replyNonce,
          ]),
        );
        authorized = true;
    }
  }

  /// Forgets the saved handshake key, as after another app took the sensor.
  void forgetAuthKey() => _authKey = null;

  Uint8List _randomBytes(int n) =>
      Uint8List.fromList(List.generate(n, (_) => random.nextInt(256)));

  /// One encrypted minute on the data plane; only after authorization.
  void sendMinute(int lifeCount, int mgdl) {
    if (!authorized) throw StateError('not authorized');
    final frame = DataPlaneCrypto(sessionKeys).encrypt(
      realtimePlaintext(lifeCount: lifeCount, currentWord: mgdl),
      sequence: lifeCount,
      kind: PacketKind.glucoseData,
    );
    _channels[Libre3Characteristic.glucoseData]!
      ..add(frame.sublist(0, 15))
      ..add(frame.sublist(15));
  }
}
