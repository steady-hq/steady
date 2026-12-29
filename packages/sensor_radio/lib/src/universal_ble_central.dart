import 'dart:async';
import 'dart:typed_data';

import 'package:steady_core/steady_core.dart';
import 'package:universal_ble/universal_ble.dart' hide BleCentral;

/// [BleCentral] over the `universal_ble` plugin.
///
/// It takes the plugin's app-wide connection callback, so there must be
/// only one of these in an app.
final class UniversalBleCentral implements BleCentral {
  UniversalBleCentral({
    void Function(String message)? log,
    this.powerTimeout = const Duration(seconds: 5),
  }) : _log = log ?? ((_) {}) {
    UniversalBle.onConnectionChange = _onConnectionChange;
  }

  /// The plugin always bounds a connect; this is its "never".
  static const _unbounded = Duration(days: 20);

  final void Function(String) _log;

  /// How long to wait for the phone to say whether Bluetooth is on. iOS
  /// does not know until a moment after the app first asks, and asks the
  /// person for permission in between.
  final Duration powerTimeout;

  final _events = StreamController<BleConnectionEvent>.broadcast();

  void _onConnectionChange(BleConnectionChange change) {
    _log(
      change.isConnected
          ? 'connected'
          : 'disconnected (${change.errorCode?.name ?? 'requested'}, '
                '${change.nativeErrorCode})',
    );
    _events.add(
      BleConnectionEvent(
        deviceId: change.deviceId,
        connected: change.isConnected,
      ),
    );
  }

  @override
  Stream<BleConnectionEvent> get connectionEvents => _events.stream;

  @override
  Stream<BleScanResult> scan(String serviceUuid) {
    late final StreamController<BleScanResult> controller;
    StreamSubscription<BleDevice>? results;
    var cancelled = false;
    controller = StreamController<BleScanResult>(
      onListen: () async {
        try {
          await _ready();
          if (cancelled) return;
          results = UniversalBle.scanStream.listen(
            (d) => controller.add(
              BleScanResult(deviceId: d.deviceId, name: d.name),
            ),
            onError: (Object e) => controller.addError(_sourceError(e)),
          );
          await UniversalBle.startScan(
            scanFilter: ScanFilter(withServices: [serviceUuid]),
          );
          // Cancelled while the scan was starting: stop it after all.
          if (cancelled) await UniversalBle.stopScan();
        } on Object catch (e) {
          if (cancelled) return;
          controller.addError(_sourceError(e));
          await controller.close();
        }
      },
      onCancel: () async {
        cancelled = true;
        final listening = results;
        if (listening == null) return;
        await listening.cancel();
        try {
          await UniversalBle.stopScan();
        } on Object catch (e) {
          _log('stopping the scan failed: $e');
        }
      },
    );
    return controller.stream;
  }

  @override
  Future<List<BleScanResult>> systemDevices(String serviceUuid) =>
      _guard(() async {
        await _ready();
        final devices = await UniversalBle.getSystemDevices(
          withServices: [serviceUuid],
        );
        return [
          for (final d in devices)
            BleScanResult(deviceId: d.deviceId, name: d.name),
        ];
      });

  @override
  Future<void> connect(String deviceId, {bool autoConnect = false}) =>
      _guard(() async {
        await _ready();
        await UniversalBle.connect(
          deviceId,
          timeout: _unbounded,
          autoConnect: autoConnect,
        );
        await UniversalBle.discoverServices(deviceId);
      });

  @override
  Future<void> subscribe(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
  ) => _guard(
    () => UniversalBle.subscribeNotifications(
      deviceId,
      serviceUuid,
      characteristicUuid,
    ),
  );

  @override
  Stream<Uint8List> values(String deviceId, String characteristicUuid) =>
      UniversalBle.characteristicValueStream(deviceId, characteristicUuid);

  @override
  Future<void> write(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
    Uint8List value,
  ) => _guard(
    () => UniversalBle.write(deviceId, serviceUuid, characteristicUuid, value),
  );

  @override
  Future<void> disconnect(String deviceId) =>
      _guard(() => UniversalBle.disconnect(deviceId));

  /// Asks for permission if needed and throws unless Bluetooth is on.
  Future<void> _ready() async {
    await UniversalBle.requestPermissions();
    var state = await UniversalBle.getBluetoothAvailabilityState();
    if (!_settled(state)) {
      state = await UniversalBle.availabilityStream
          .firstWhere(_settled)
          .timeout(powerTimeout, onTimeout: () => state);
    }
    switch (state) {
      case AvailabilityState.poweredOn:
        return;
      case AvailabilityState.unauthorized:
        throw const SourceException(
          SourceErrorKind.permissionDenied,
          'Bluetooth is not allowed for this app',
        );
      case AvailabilityState.unsupported:
        throw const SourceException(
          SourceErrorKind.unavailable,
          'this phone has no Bluetooth LE',
        );
      case AvailabilityState.poweredOff ||
          AvailabilityState.unknown ||
          AvailabilityState.resetting:
        throw SourceException(
          SourceErrorKind.bluetoothOff,
          'Bluetooth is ${state.name}',
        );
    }
  }

  static bool _settled(AvailabilityState state) =>
      state != AvailabilityState.unknown &&
      state != AvailabilityState.resetting;

  static Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on Object catch (e) {
      throw _sourceError(e);
    }
  }

  static SourceException _sourceError(Object error) {
    if (error is SourceException) return error;
    if (error is! UniversalBleException) {
      return SourceException(SourceErrorKind.unknown, '$error');
    }
    final kind = switch (error.code) {
      UniversalBleErrorCode.bluetoothNotEnabled => SourceErrorKind.bluetoothOff,
      UniversalBleErrorCode.bluetoothNotAllowed ||
      UniversalBleErrorCode.bluetoothUnauthorized ||
      UniversalBleErrorCode.accessDenied => SourceErrorKind.permissionDenied,
      UniversalBleErrorCode.bluetoothNotAvailable ||
      UniversalBleErrorCode.notSupported => SourceErrorKind.unavailable,
      UniversalBleErrorCode.deviceNotFound ||
      UniversalBleErrorCode.deviceDisconnected ||
      UniversalBleErrorCode.connectionFailed ||
      UniversalBleErrorCode.connectionTimeout => SourceErrorKind.sensorNotFound,
      _ => SourceErrorKind.unknown,
    };
    return SourceException(kind, '${error.code.name}: ${error.message}');
  }
}
