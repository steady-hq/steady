import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sensor_radio/src/universal_ble_central.dart';
import 'package:steady_core/steady_core.dart' show SourceErrorKind;
import 'package:steady_core/steady_core.dart' as core;
import 'package:universal_ble/universal_ble.dart';

const _service = '089810cc-ef89-11e9-81b4-2a2ae2dbcce4';
const _characteristic = '0898177a-ef89-11e9-81b4-2a2ae2dbcce4';

/// The plugin's native side.
final class FakePlatform extends UniversalBlePlatform {
  AvailabilityState state = AvailabilityState.poweredOn;
  Object? permissionError;
  Object? writeError;

  /// Whether a connect is answered; otherwise it stays pending.
  bool answers = true;
  final calls = <String>[];
  Duration? connectTimeout;

  @override
  Future<AvailabilityState> getBluetoothAvailabilityState() async => state;

  @override
  Future<void> requestPermissions({
    bool withAndroidFineLocation = false,
  }) async {
    if (permissionError case final e?) throw e;
  }

  @override
  Future<void> startScan({
    ScanFilter? scanFilter,
    PlatformConfig? platformConfig,
  }) async {
    calls.add('scan ${scanFilter!.withServices.single}');
  }

  @override
  Future<void> stopScan() async => calls.add('stop scan');

  @override
  Future<void> connect(
    String deviceId, {
    Duration? connectionTimeout,
    bool autoConnect = false,
    ConnectionPlatformConfig? platformConfig,
  }) async {
    connectTimeout = connectionTimeout;
    calls.add('connect $deviceId${autoConnect ? ' auto' : ''}');
    if (answers) updateConnection(deviceId, true);
  }

  @override
  Future<void> disconnect(String deviceId) async {
    calls.add('disconnect $deviceId');
    updateConnection(deviceId, false);
  }

  @override
  Future<BleConnectionState> getConnectionState(String deviceId) async =>
      BleConnectionState.connected;

  @override
  Future<List<BleService>> discoverServices(
    String deviceId,
    bool withDescriptors, {
    DiscoverServicesPlatformConfig? platformConfig,
  }) async {
    calls.add('discover $deviceId');
    return [];
  }

  @override
  Future<void> setNotifiable(
    String deviceId,
    String service,
    String characteristic,
    BleInputProperty bleInputProperty,
  ) async => calls.add('${bleInputProperty.name} $characteristic');

  @override
  Future<void> writeValue(
    String deviceId,
    String service,
    String characteristic,
    Uint8List value,
    BleOutputProperty bleOutputProperty,
  ) async {
    if (writeError case final e?) throw e;
    calls.add('${bleOutputProperty.name} $value');
  }

  @override
  Future<List<BleDevice>> getSystemDevices(List<String>? withServices) async =>
      [BleDevice(deviceId: 'held', name: 'By another app')];

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Matcher _fails(SourceErrorKind kind) =>
    throwsA(isA<core.SourceException>().having((e) => e.kind, 'kind', kind));

void main() {
  late FakePlatform platform;
  late UniversalBleCentral central;
  final log = <String>[];

  setUp(() {
    log.clear();
    platform = FakePlatform();
    UniversalBle.setInstance(platform);
    central = UniversalBleCentral(
      log: log.add,
      powerTimeout: const Duration(milliseconds: 20),
    );
  });

  test('scans for the service while listened to', () async {
    final found = central.scan(_service).first;
    await pumpEventQueue();
    platform.updateScanResult(BleDevice(deviceId: 'AB', name: 'Sensor'));
    final result = await found;
    expect(result.deviceId, 'ab');
    expect(result.name, 'Sensor');
    await pumpEventQueue();
    expect(platform.calls, ['scan $_service', 'stop scan']);
  });

  test('a scan with Bluetooth off reports it and ends', () async {
    platform.state = AvailabilityState.poweredOff;
    await expectLater(
      central.scan(_service),
      emitsInOrder([
        emitsError(
          isA<core.SourceException>().having(
            (e) => e.kind,
            'kind',
            SourceErrorKind.bluetoothOff,
          ),
        ),
        emitsDone,
      ]),
    );
    expect(platform.calls, isEmpty);
  });

  test('connects without a time limit of its own, then discovers', () async {
    await central.connect('ab', autoConnect: true);
    expect(platform.calls, ['connect ab auto', 'discover ab']);
    expect(platform.connectTimeout, greaterThan(const Duration(days: 1)));
  });

  test('a pending connect ends when it is called off', () async {
    platform.answers = false;
    final connecting = expectLater(
      central.connect('ab'),
      _fails(SourceErrorKind.unknown),
    );
    await pumpEventQueue();
    await central.disconnect('ab');
    await connecting;
    expect(platform.calls, isNot(contains('discover ab')));
  });

  test('a failed connect means the sensor was not found', () async {
    platform.answers = false;
    final connecting = expectLater(
      central.connect('ab'),
      _fails(SourceErrorKind.sensorNotFound),
    );
    await pumpEventQueue();
    platform.updateConnection(
      'ab',
      false,
      'gone',
      UniversalBleErrorCode.connectionFailed,
    );
    await connecting;
  });

  test('reports every connection change and logs why', () async {
    final events = <String>[];
    central.connectionEvents.listen(
      (e) => events.add('${e.deviceId} ${e.connected}'),
    );
    platform
      ..updateConnection('ab', true)
      ..updateConnection(
        'ab',
        false,
        'x',
        UniversalBleErrorCode.connectionTimeout,
        6,
      );
    await pumpEventQueue();
    expect(events, ['ab true', 'ab false']);
    expect(log.last, 'disconnected (connectionTimeout, 6)');
    // Device identifiers stay out of the log.
    expect(log.join(), isNot(contains('ab ')));
  });

  test('subscribes, delivers values and writes with response', () async {
    final values = <List<int>>[];
    central.values('ab', _characteristic).listen(values.add);
    await central.subscribe('ab', _service, _characteristic);
    platform.updateCharacteristicValue(
      'AB',
      _characteristic,
      Uint8List.fromList([1, 2]),
      null,
      serviceId: _service,
    );
    await central.write(
      'ab',
      _service,
      _characteristic,
      Uint8List.fromList([3]),
    );
    await pumpEventQueue();
    expect(values, [
      [1, 2],
    ]);
    expect(platform.calls, [
      'notification $_characteristic',
      'withResponse [3]',
    ]);
  });

  test('lists devices the system holds', () async {
    final devices = await central.systemDevices(_service);
    expect(devices.single.deviceId, 'held');
  });

  test('says what is wrong with Bluetooth', () async {
    Future<void> connect() => central.connect('ab');
    for (final (state, kind) in [
      (AvailabilityState.poweredOff, SourceErrorKind.bluetoothOff),
      (AvailabilityState.unknown, SourceErrorKind.bluetoothOff),
      (AvailabilityState.unauthorized, SourceErrorKind.permissionDenied),
      (AvailabilityState.unsupported, SourceErrorKind.unavailable),
    ]) {
      platform.state = state;
      await expectLater(connect(), _fails(kind), reason: state.name);
    }
    platform
      ..state = AvailabilityState.poweredOn
      ..permissionError = UniversalBleException(
        code: UniversalBleErrorCode.bluetoothUnauthorized,
        message: 'no',
      );
    await expectLater(connect(), _fails(SourceErrorKind.permissionDenied));
    expect(platform.calls, isEmpty);
  });

  test('waits for the phone to say Bluetooth is on', () async {
    platform.state = AvailabilityState.unknown;
    final connecting = central.connect('ab');
    await pumpEventQueue();
    platform
      ..state = AvailabilityState.poweredOn
      ..updateAvailability(AvailabilityState.poweredOn);
    await connecting;
  });

  test('a lost link during a write is a missing sensor', () async {
    platform.writeError = UniversalBleException(
      code: UniversalBleErrorCode.deviceDisconnected,
      message: 'gone',
    );
    await expectLater(
      central.write('ab', _service, _characteristic, Uint8List(1)),
      _fails(SourceErrorKind.sensorNotFound),
    );
  });
}
