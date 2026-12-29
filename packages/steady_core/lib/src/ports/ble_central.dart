import 'dart:async';
import 'dart:typed_data';

import 'package:meta/meta.dart';

/// A device seen while scanning, or one the system is already connected to.
@immutable
final class BleScanResult {
  const BleScanResult({required this.deviceId, this.name});

  /// What the platform calls the device: its address on Android, an opaque
  /// identifier on iOS.
  final String deviceId;

  /// The advertised local name, when there is one.
  final String? name;
}

/// A change in one device's connection.
@immutable
final class BleConnectionEvent {
  const BleConnectionEvent({required this.deviceId, required this.connected});

  final String deviceId;
  final bool connected;
}

/// The phone's Bluetooth central, as plainly as a plugin offers it, and with
/// no knowledge of any one sensor. A thin adapter over a Flutter BLE plugin
/// implements it; a per-sensor transport (such as `CentralLibre3Transport`)
/// adds what its protocol needs. One adapter owns the plugin for the whole
/// app, because a BLE plugin keeps a single connection state and, on iOS,
/// one state-restoration identity.
///
/// Failures are thrown as `SourceException` (`bluetoothOff`,
/// `permissionDenied`, ...).
abstract interface class BleCentral {
  /// Devices advertising [serviceUuid]. Scanning lasts while the stream is
  /// listened to.
  Stream<BleScanResult> scan(String serviceUuid);

  /// Connect and disconnect for every device, so a caller can notice a link
  /// that drops and comes back — a sensor that reconnects every few minutes,
  /// or another app taking the connection.
  Stream<BleConnectionEvent> get connectionEvents;

  /// Devices the system already holds a connection to that offer
  /// [serviceUuid]; another app may own the link.
  Future<List<BleScanResult>> systemDevices(String serviceUuid);

  /// Connects and discovers services. With [autoConnect] the platform waits
  /// for the device to appear and, where the OS supports it, reconnects it;
  /// the future completes when the link is first up. No timeout is imposed
  /// here: a caller that wants one bounds the call itself.
  Future<void> connect(String deviceId, {bool autoConnect = false});

  /// Turns on notifications for one characteristic.
  Future<void> subscribe(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
  );

  /// Every notification from [characteristicUuid] of [deviceId].
  Stream<Uint8List> values(String deviceId, String characteristicUuid);

  /// Writes with response.
  Future<void> write(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
    Uint8List value,
  );

  Future<void> disconnect(String deviceId);
}
