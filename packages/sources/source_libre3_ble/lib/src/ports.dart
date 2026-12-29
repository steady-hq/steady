import 'dart:typed_data';

import 'package:meta/meta.dart';

import 'protocol/bytes.dart';
import 'protocol/certificates.dart';
import 'protocol/data_plane.dart';

/// The GATT characteristics the source uses, by the first group of their
/// UUID (`xxxxxxxx-EF89-11E9-81B4-2A2AE2DBCCE4`).
enum Libre3Characteristic {
  glucoseData('0898177a'),
  patchStatus('08981482'),
  patchControl('08981338'),
  historicData('0898195a'),
  secCertData('089823fa'),
  secChallengeData('089822ce'),
  secCommandResponse('08982198');

  const Libre3Characteristic(this.prefix);

  final String prefix;

  String get uuid => '$prefix-ef89-11e9-81b4-2a2ae2dbcce4';

  /// The service to scan for.
  static const dataServiceUuid = '089810cc-ef89-11e9-81b4-2a2ae2dbcce4';
  static const securityServiceUuid = '0898203a-ef89-11e9-81b4-2a2ae2dbcce4';
}

/// The Bluetooth the protocol needs, and nothing more. A thin adapter over
/// a Flutter BLE plugin implements it for both platforms; tests use a fake
/// sensor. Failures are thrown as `SourceException`.
abstract interface class Libre3BleTransport {
  /// Connects to the sensor with this address and discovers its services.
  /// With [wait], a sensor connected to before is waited for however long
  /// it takes to come back in range; otherwise this gives up after a while.
  Future<void> connect(String bleAddress, {bool wait = false});

  /// The connection dropped without [disconnect] being called.
  Stream<void> get linkLost;

  /// Enables notifications on [characteristic] and delivers each one.
  Stream<Uint8List> notifications(Libre3Characteristic characteristic);

  Future<void> write(Libre3Characteristic characteristic, Uint8List value);

  Future<void> disconnect();
}

/// What the app must remember about a paired sensor to reconnect without
/// another NFC scan. It belongs in the platform keychain.
@immutable
final class Libre3Pairing {
  const Libre3Pairing({
    required this.serial,
    required this.bleAddress,
    required this.blePin,
    required this.receiverId,
    this.sensorStart,
    this.authKey,
    this.credentialLabel,
  });

  final String serial;
  final String bleAddress;
  final Uint8List blePin;
  final int receiverId;

  /// When the sensor's minute counter was zero. Readings are timed from
  /// it. Null until the first frame arrives.
  final DateTime? sensorStart;

  /// The handshake key the sensor accepted last time, which allows a short
  /// reconnect. Null until the first handshake succeeds.
  final Uint8List? authKey;

  /// Which app credential the sensor was paired with.
  final String? credentialLabel;

  /// Reads what [toJson] wrote. Throws `FormatException` on anything else.
  factory Libre3Pairing.fromJson(Map<String, Object?> json) {
    try {
      final start = json['sensorStart'] as String?;
      final authKey = json['authKey'] as String?;
      return Libre3Pairing(
        serial: json['serial']! as String,
        bleAddress: json['bleAddress']! as String,
        blePin: unhex(json['blePin']! as String),
        receiverId: json['receiverId']! as int,
        sensorStart: start == null ? null : DateTime.parse(start).toUtc(),
        authKey: authKey == null ? null : unhex(authKey),
        credentialLabel: json['credentialLabel'] as String?,
      );
    } on TypeError {
      throw const FormatException('not a saved Libre 3 pairing');
    }
  }

  /// For the platform keychain: it holds the PIN and the handshake key.
  Map<String, Object?> toJson() => {
    'serial': serial,
    'bleAddress': bleAddress,
    'blePin': hex(blePin),
    'receiverId': receiverId,
    if (sensorStart != null) 'sensorStart': sensorStart!.toIso8601String(),
    if (authKey != null) 'authKey': hex(authKey!),
    if (credentialLabel != null) 'credentialLabel': credentialLabel,
  };

  /// The local name the sensor advertises: its address without colons.
  /// iOS hides Bluetooth addresses, so a scan matches on this instead.
  String get advertisedName => bleAddress.replaceAll(':', '').toUpperCase();

  Libre3Pairing withSensorStart(DateTime start) =>
      _copy(sensorStart: start.toUtc());

  Libre3Pairing withAuthorization(Libre3Authorization authorization) => _copy(
    authKey: authorization.authKey,
    credentialLabel: authorization.credentialLabel,
  );

  Libre3Pairing _copy({
    DateTime? sensorStart,
    Uint8List? authKey,
    String? credentialLabel,
  }) => Libre3Pairing(
    serial: serial,
    bleAddress: bleAddress,
    blePin: blePin,
    receiverId: receiverId,
    sensorStart: sensorStart ?? this.sensorStart,
    authKey: authKey ?? this.authKey,
    credentialLabel: credentialLabel ?? this.credentialLabel,
  );
}

abstract interface class Libre3PairingStore {
  Future<Libre3Pairing?> load();
  Future<void> save(Libre3Pairing pairing);
  Future<void> clear();
}

final class InMemoryLibre3PairingStore implements Libre3PairingStore {
  InMemoryLibre3PairingStore([this._pairing]);

  Libre3Pairing? _pairing;

  @override
  Future<Libre3Pairing?> load() async => _pairing;

  @override
  Future<void> save(Libre3Pairing pairing) async => _pairing = pairing;

  @override
  Future<void> clear() async => _pairing = null;
}

/// The NFC step: scan the sensor and send it the activate or
/// switch-receiver command. A thin adapter over an NFC plugin implements it.
abstract interface class Libre3Pairer {
  /// Pairs with the sensor held against the phone. [receiverId] is the id it
  /// was started with, when the person knows it.
  Future<Libre3Pairing> pair({int? receiverId});
}

/// What a successful handshake yields.
@immutable
final class Libre3Authorization {
  const Libre3Authorization({
    required this.keys,
    this.authKey,
    this.credentialLabel,
  });

  /// Keys for this connection's data frames.
  final Libre3SessionKeys keys;

  /// To be saved with the pairing for the next reconnect.
  final Uint8List? authKey;
  final String? credentialLabel;
}

/// The security handshake that turns a fresh connection into session keys.
/// `Libre3Handshake` is the real one; tests may substitute a fake.
abstract interface class Libre3Authorizer {
  Future<Libre3Authorization> authorize(
    Libre3BleTransport transport,
    Libre3Pairing pairing,
  );
}

/// Where the app credentials come from. The package ships none: the app
/// decides (a downloaded file, a build-time secret, a file the person
/// supplies) and implements this in `app/lib/app/`.
abstract interface class Libre3CredentialSource {
  /// Credentials to try, best first. Throws `SourceException` when none
  /// can be obtained.
  Future<List<Libre3AppCredential>> load();
}
