import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:nfc_manager/nfc_manager.dart';
import 'package:nfc_manager/nfc_manager_android.dart';
import 'package:nfc_manager/nfc_manager_ios.dart';
import 'package:source_libre3_ble/source_libre3_ble.dart';
import 'package:steady_core/steady_core.dart';

/// [Libre3NfcReader] over the `nfc_manager` plugin.
final class NfcManagerReader implements Libre3NfcReader {
  NfcManagerReader({
    required this._prompt,
    void Function(String message)? log,
    NfcManager? manager,
    Libre3NfcTag? Function(NfcTag tag)? open,
    this.scanTimeout = const Duration(seconds: 60),
  }) : _log = log ?? ((_) {}),
       _given = manager,
       _open = open ?? openLibre3Tag;

  final String _prompt;
  final void Function(String) _log;
  final NfcManager? _given;
  final Libre3NfcTag? Function(NfcTag) _open;

  /// How long to wait for a sensor. An iPhone ends its scan by itself after
  /// a minute; Android would wait forever.
  final Duration scanTimeout;

  @override
  Future<T> scan<T>(Future<T> Function(Libre3NfcTag tag) body) async {
    final manager = _given ?? NfcManager.instance;
    switch (await manager.checkAvailability()) {
      case NfcAvailability.enabled:
        break;
      case NfcAvailability.disabled:
        throw const SourceException(
          SourceErrorKind.unavailable,
          'NFC is turned off',
        );
      case NfcAvailability.unsupported:
        throw const SourceException(
          SourceErrorKind.unavailable,
          'this phone cannot read NFC',
        );
    }
    final found = Completer<Libre3NfcTag>();
    void fail(SourceException e) {
      if (!found.isCompleted) found.completeError(e);
    }

    // The session can end before anything waits on `found`.
    found.future.ignore();
    await manager.startSession(
      pollingOptions: {NfcPollingOption.iso15693},
      alertMessageIos: _prompt,
      onDiscovered: (tag) {
        if (found.isCompleted) return;
        final sensor = _open(tag);
        if (sensor == null) {
          fail(
            const SourceException(
              SourceErrorKind.sensorNotFound,
              'not a sensor',
            ),
          );
        } else {
          found.complete(sensor);
        }
      },
      onSessionErrorIos: (e) {
        _log('nfc session ended: ${e.code.name}');
        fail(SourceException(SourceErrorKind.sensorNotFound, e.message));
      },
    );
    try {
      final tag = await found.future.timeout(
        scanTimeout,
        onTimeout: () => throw const SourceException(
          SourceErrorKind.sensorNotFound,
          'no sensor was scanned',
        ),
      );
      final result = await body(tag);
      await _stop(manager);
      return result;
    } on SourceException {
      await _stop(manager, failed: true);
      rethrow;
    } on Object catch (e) {
      await _stop(manager, failed: true);
      throw SourceException(SourceErrorKind.unknown, '$e');
    }
  }

  Future<void> _stop(NfcManager manager, {bool failed = false}) async {
    try {
      await manager.stopSession(
        errorMessageIos: failed ? 'The scan did not work.' : null,
      );
    } on Object catch (e) {
      _log('ending the nfc session failed: $e');
    }
  }
}

/// [tag] as a sensor, or null when it is another kind of tag.
Libre3NfcTag? openLibre3Tag(NfcTag tag) {
  switch (defaultTargetPlatform) {
    case TargetPlatform.iOS:
      final t = Iso15693Ios.from(tag);
      if (t == null) return null;
      return IosLibre3Tag(
        (code, parameters) => t.customCommand(
          requestFlags: {Iso15693RequestFlagIos.highDataRate},
          customCommandCode: code,
          customRequestParameters: parameters,
        ),
      );
    case TargetPlatform.android:
      final t = NfcVAndroid.from(tag);
      return t == null ? null : AndroidLibre3Tag(t.transceive);
    default:
      return null;
  }
}

/// iOS adds the manufacturer code and strips the flags byte of the answer;
/// a refusal arrives as an error instead.
@visibleForTesting
final class IosLibre3Tag implements Libre3NfcTag {
  IosLibre3Tag(this._send);

  final Future<Uint8List> Function(int code, Uint8List parameters) _send;

  static final _refusal = RegExp(r'ISO15693TagResponseErrorCode\D*?(\d+)');

  @override
  Future<Uint8List> command(int code, [List<int> parameters = const []]) async {
    try {
      final answer = await _send(code, Uint8List.fromList(parameters));
      return Uint8List.fromList([0x00, ...answer]);
    } on PlatformException catch (e) {
      final refused = _refusal.firstMatch('${e.code} ${e.message}');
      if (refused == null) {
        throw SourceException(SourceErrorKind.sensorNotFound, e.code);
      }
      return Uint8List.fromList([0x01, int.parse(refused.group(1)!) & 0xff]);
    }
  }
}

/// Android sends and returns whole frames.
@visibleForTesting
final class AndroidLibre3Tag implements Libre3NfcTag {
  AndroidLibre3Tag(this._transceive);

  static const _highDataRate = 0x02;
  static const _manufacturer = 0x7a;

  final Future<Uint8List> Function(Uint8List frame) _transceive;

  @override
  Future<Uint8List> command(int code, [List<int> parameters = const []]) async {
    try {
      return await _transceive(
        Uint8List.fromList([_highDataRate, code, _manufacturer, ...parameters]),
      );
    } on PlatformException catch (e) {
      throw SourceException(SourceErrorKind.sensorNotFound, e.code);
    }
  }
}
