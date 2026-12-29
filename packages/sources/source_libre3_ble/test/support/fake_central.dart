import 'dart:async';
import 'dart:typed_data';

import 'package:source_libre3_ble/source_libre3_ble.dart';
import 'package:steady_core/steady_core.dart';

/// A phone's Bluetooth with one sensor in range, behaving like a real
/// stack: a notification only arrives once its subscription was
/// acknowledged, and every call takes a moment.
final class FakeCentral implements BleCentral {
  FakeCentral(this.sensor, {required this.deviceId, required this.name});

  /// The peripheral: any fake sensor.
  final Libre3BleTransport sensor;
  final String deviceId;
  String? name;

  /// Other devices advertising the same service, seen first.
  final others = <BleScanResult>[];
  bool inRange = true;
  bool bluetoothOff = false;
  bool forgetDevice = false;
  bool hangWrites = false;
  var scans = 0;
  final connected = <String>[];
  final subscribed = <String>[];
  final writes = <String>[];

  final _values = <String, StreamController<Uint8List>>{};
  final _feeds = <StreamSubscription<Uint8List>>[];

  static Future<void> _moment() => Future<void>.delayed(Duration.zero);

  static Libre3Characteristic _characteristic(String uuid) =>
      Libre3Characteristic.values.firstWhere((c) => c.uuid == uuid);

  @override
  Stream<BleScanResult> scan(String serviceUuid) async* {
    if (bluetoothOff) {
      throw const SourceException(SourceErrorKind.bluetoothOff);
    }
    scans++;
    yield* Stream.fromIterable(others);
    if (inRange) yield BleScanResult(deviceId: deviceId, name: name);
    await Completer<void>().future; // scanning goes on until cancelled
  }

  @override
  Stream<BleConnectionEvent> get connectionEvents => _events.stream;

  final _events = StreamController<BleConnectionEvent>.broadcast(sync: true);
  final disconnected = <String>[];

  /// Set to keep a connect pending until it completes.
  Completer<void>? hold;

  /// The link goes down without the app asking for it.
  void drop() =>
      _events.add(BleConnectionEvent(deviceId: deviceId, connected: false));

  @override
  Future<List<BleScanResult>> systemDevices(String serviceUuid) async =>
      const [];

  @override
  Future<void> connect(String id, {bool autoConnect = false}) async {
    await _moment();
    if (hold case final h?) await h.future;
    if (id != deviceId || !inRange || forgetDevice) {
      forgetDevice = false;
      throw const SourceException(SourceErrorKind.sensorNotFound);
    }
    connected.add(id);
    await sensor.connect('ignored');
  }

  @override
  Future<void> subscribe(
    String id,
    String serviceUuid,
    String characteristicUuid,
  ) async {
    final c = _characteristic(characteristicUuid);
    final security = c.name.startsWith('sec');
    final expected = security
        ? Libre3Characteristic.securityServiceUuid
        : Libre3Characteristic.dataServiceUuid;
    if (serviceUuid != expected) {
      throw StateError('$c is not in $serviceUuid');
    }
    await _moment();
    await _moment();
    subscribed.add(c.name);
    _feeds.add(
      sensor
          .notifications(c)
          .listen((v) => _values[characteristicUuid]?.add(v)),
    );
  }

  @override
  Stream<Uint8List> values(String id, String characteristicUuid) =>
      (_values[characteristicUuid] ??= StreamController.broadcast()).stream;

  @override
  Future<void> write(
    String id,
    String serviceUuid,
    String characteristicUuid,
    Uint8List value,
  ) async {
    if (hangWrites) return Completer<void>().future;
    await _moment();
    final c = _characteristic(characteristicUuid);
    writes.add(c.name);
    await sensor.write(c, value);
  }

  @override
  Future<void> disconnect(String id) async {
    disconnected.add(id);
    hold?.completeError(
      const SourceException(SourceErrorKind.unknown, 'called off'),
    );
    hold = null;
    for (final f in _feeds) {
      await f.cancel();
    }
    _feeds.clear();
    await sensor.disconnect();
  }
}
