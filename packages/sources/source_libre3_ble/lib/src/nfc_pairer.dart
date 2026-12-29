import 'dart:typed_data';

import 'package:steady_core/steady_core.dart';

import 'ports.dart';
import 'protocol/nfc.dart';

/// One sensor held against the phone. A thin adapter over an NFC plugin
/// implements it (ISO 15693 custom commands with manufacturer code 0x7a).
abstract interface class Libre3NfcTag {
  /// Sends the custom command [code] with [parameters] and returns the
  /// response with its leading flags byte: `00 ...` on success, or
  /// `01 <error code>` when the sensor refuses. Platforms that strip the
  /// flags byte (iOS) put a zero back in front.
  Future<Uint8List> command(int code, [List<int> parameters = const []]);
}

/// The phone's NFC reader.
abstract interface class Libre3NfcReader {
  /// Waits for a sensor, runs [body] against it and ends the scan. Throws
  /// `SourceException` when NFC is off, missing or the scan is cancelled.
  Future<T> scan<T>(Future<T> Function(Libre3NfcTag tag) body);
}

/// The sensor's answer when the receiver id is not the one it was started
/// with.
const libre3NfcReceiverMismatch = 0xb1;

/// The NFC step of pairing: reads the sensor, then moves it to this app.
///
/// A sensor that has not been started is refused unless [startNewSensors]
/// is set, because starting one begins its wear period and cannot be
/// undone.
final class NfcLibre3Pairer implements Libre3Pairer {
  NfcLibre3Pairer({
    required this._reader,
    required this._clock,
    required this._receiverIds,
    this.startNewSensors = false,
  });

  final Libre3NfcReader _reader;
  final Clock _clock;

  /// The 32-bit ids this app may present, best first. To take over a sensor
  /// another app started it must be that app's id (see `receiverIdFor`);
  /// the sensor refuses a wrong one and changes nothing, so each is tried
  /// in turn.
  final Future<List<int>> Function() _receiverIds;
  final bool startNewSensors;

  @override
  Future<Libre3Pairing> pair({int? receiverId}) async {
    final known = receiverId;
    final receiverIds = {?known, ...await _receiverIds()};
    if (receiverIds.isEmpty) {
      throw const SourceException(
        SourceErrorKind.authFailed,
        'the account the sensor was started with is not known',
      );
    }
    return _reader.scan((tag) async {
      final Libre3PatchInfo patch;
      try {
        patch = Libre3PatchInfo.parse(
          _accepted(await tag.command(Libre3NfcCommand.patchInfo)),
        );
      } on FormatException {
        throw const SourceException(
          SourceErrorKind.sensorNotFound,
          'not a Libre 3 sensor',
        );
      }
      if (patch.isNew && !startNewSensors) {
        throw const SourceException(
          SourceErrorKind.unavailable,
          'sensor has not been started',
        );
      }
      late Uint8List response;
      late int receiverId;
      for (receiverId in receiverIds) {
        response = await tag.command(
          patch.isNew
              ? Libre3NfcCommand.activate
              : Libre3NfcCommand.switchReceiver,
          activationBody(time: _clock(), receiverId: receiverId),
        );
        if (!_isMismatch(response)) break;
      }
      _accepted(response);
      final Libre3ActivationResponse activation;
      try {
        activation = Libre3ActivationResponse.parse(response);
      } on FormatException {
        throw const SourceException(
          SourceErrorKind.unknown,
          'unexpected answer to the pairing command',
        );
      }
      return Libre3Pairing(
        serial: patch.serial,
        bleAddress: activation.bleAddress,
        blePin: activation.blePin,
        receiverId: receiverId,
      );
    });
  }

  static bool _isMismatch(Uint8List response) =>
      response.length > 1 &&
      response[0] & 0x01 != 0 &&
      response[1] == libre3NfcReceiverMismatch;

  Uint8List _accepted(Uint8List response) {
    if (response.isEmpty) {
      throw const SourceException(
        SourceErrorKind.sensorNotFound,
        'no answer from the sensor',
      );
    }
    if (response[0] & 0x01 == 0) return response;
    final code = response.length > 1 ? response[1] : 0;
    if (_isMismatch(response)) {
      throw const SourceException(
        SourceErrorKind.authFailed,
        'the sensor was started with another app or account',
      );
    }
    throw SourceException(
      SourceErrorKind.unavailable,
      'sensor refused the command (0x${code.toRadixString(16)})',
    );
  }
}
