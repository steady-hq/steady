import 'dart:async';
import 'dart:collection';
import 'dart:math';
import 'dart:typed_data';

import 'package:steady_core/steady_core.dart';

import 'ports.dart';
import 'protocol/data_plane.dart';
import 'protocol/receiver_id.dart';
import 'protocol/records.dart';

/// A Libre 3 read directly over Bluetooth: a live value every minute plus
/// the sensor's 5-minute history records.
///
/// Runs in pure Dart and is tested against a fake sensor; it has not yet
/// talked to a real one. When the connection drops it reconnects by itself.
final class Libre3BleSource implements GlucoseSource {
  Libre3BleSource({
    required this._transport,
    required this._authorizer,
    required this._pairer,
    required this._store,
    required this._clock,
    Future<bool> Function()? canPair,
    this.retryDelays = const [
      Duration(seconds: 5),
      Duration(seconds: 15),
      Duration(seconds: 30),
      Duration(minutes: 1),
    ],
    void Function(String message)? log,
  }) : _canPair = canPair ?? (() async => true),
       _log = log ?? ((_) {}) {
    _lost = _transport.linkLost.listen((_) {
      _log('connection lost');
      unawaited(_reconnect());
    });
  }

  static const _glucoseHead = 15;
  static const _glucoseFrame = 35;

  /// The sensor shows no values in its first hour.
  static const warmupMinutes = 60;

  /// A sensor that keeps refusing the handshake is not asked for ever.
  static const _maxRefusals = 3;

  /// How long to wait between attempts to reconnect; the last one repeats.
  final List<Duration> retryDelays;

  final Libre3BleTransport _transport;
  final Libre3Authorizer _authorizer;
  final Libre3Pairer _pairer;
  final Libre3PairingStore _store;
  final Clock _clock;
  final void Function(String) _log;

  /// Whether the account the sensor was started with is known.
  final Future<bool> Function() _canPair;
  late final StreamSubscription<void> _lost;

  /// Grows whenever the sensor changes or is let go, which ends any
  /// reconnecting that is under way.
  var _generation = 0;
  Completer<void>? _pause;
  var _reconnecting = false;

  final _status = Latest<SourceStatus>(const SourceStatus.needsSetup());
  final _live = StreamController<List<GlucoseReading>>.broadcast();
  final _subscriptions = <StreamSubscription<Uint8List>>[];

  /// Readings by sensor minute, so a repeated frame never makes a duplicate.
  final _history = SplayTreeMap<int, GlucoseReading>();
  final _minutes = SplayTreeMap<int, GlucoseReading>();

  Libre3Pairing? _pairing;
  var _ended = false;
  DataPlaneCrypto? _crypto;
  var _glucoseParts = BytesBuilder();

  @override
  SourceId get id => SourceId.libre3Ble;

  @override
  SourceCapabilities get capabilities => const SourceCapabilities(
    live: true,
    historyDepth: Duration(days: 15),
    needsBluetooth: true,
    background: true,
  );

  @override
  Stream<SourceStatus> get status => _status.stream;

  /// Reconnects to the sensor paired earlier, if there is one. Call once
  /// after creating the source.
  Future<void> start() async {
    final pairing = await _store.load();
    if (pairing == null) return;
    _pairing = pairing;
    try {
      await _connect(pairing);
    } on SourceException catch (e) {
      _status.value = SourceStatus.error(e.kind, detail: e.message);
      _log('could not connect: ${e.kind.name}, ${e.message}');
      unawaited(_reconnect(pauseFirst: true));
    }
  }

  /// Tries until the sensor is back, ended or replaced.
  Future<void> _reconnect({bool pauseFirst = false}) async {
    if (_reconnecting || _pairing == null || _ended) return;
    _reconnecting = true;
    final generation = _generation;
    var pause = pauseFirst;
    var refusals = 0;
    try {
      for (var attempt = 0; ; attempt++) {
        if (pause) {
          final i = min(attempt, retryDelays.length - 1);
          final paused = _pause = Completer<void>();
          final timer = Timer(retryDelays[i], () {
            if (!paused.isCompleted) paused.complete();
          });
          await paused.future;
          timer.cancel();
        }
        pause = true;
        final pairing = _pairing;
        if (generation != _generation || pairing == null) return;
        try {
          await _connect(pairing, wait: true);
          return;
        } on SourceException catch (e) {
          if (generation != _generation) return;
          _status.value = SourceStatus.error(e.kind, detail: e.message);
          _log('could not reconnect: ${e.kind.name}, ${e.message}');
          if (e.kind == SourceErrorKind.permissionDenied) return;
          if (e.kind == SourceErrorKind.authFailed &&
              ++refusals == _maxRefusals) {
            return;
          }
        }
      }
    } finally {
      if (generation == _generation) _reconnecting = false;
    }
  }

  /// Ends any reconnecting under way.
  void _nextGeneration() {
    _generation++;
    _reconnecting = false;
    final pause = _pause;
    if (pause != null && !pause.isCompleted) pause.complete();
  }

  void _stillWanted(int generation) {
    if (generation == _generation) return;
    throw const SourceException(
      SourceErrorKind.unavailable,
      'connecting was called off',
    );
  }

  Future<void> _connect(Libre3Pairing initial, {bool wait = false}) async {
    final generation = _generation;
    var pairing = initial;
    await _closeLink();
    _pairing = pairing;
    _status.value = const SourceStatus.connecting();
    await _transport.connect(pairing.bleAddress, wait: wait);
    _stillWanted(generation);
    _log('connected, starting the handshake');
    final authorization = await _authorizer.authorize(_transport, pairing);
    _stillWanted(generation);
    _log(
      authorization.authKey == null
          ? 'handshake done (short)'
          : 'handshake done (full)',
    );
    if (authorization.authKey != null) {
      _pairing = pairing = pairing.withAuthorization(authorization);
      await _store.save(pairing);
    }
    _crypto = DataPlaneCrypto(authorization.keys);
    void listen(Libre3Characteristic c, void Function(Uint8List) handler) {
      _subscriptions.add(
        _transport
            .notifications(c)
            .listen(handler, onError: (Object e) => _log('$c: $e')),
      );
    }

    listen(Libre3Characteristic.patchStatus, _onPatchStatus);
    listen(Libre3Characteristic.historicData, _onHistoricData);
    listen(Libre3Characteristic.glucoseData, _onGlucoseData);
    _status.value = const SourceStatus.connected();
  }

  Future<void> _closeLink() async {
    for (final s in _subscriptions) {
      unawaited(s.cancel());
    }
    _subscriptions.clear();
    _crypto = null;
    _glucoseParts = BytesBuilder();
  }

  Uint8List? _decrypt(List<int> frame, PacketKind kind) {
    final plain = _crypto?.decrypt(frame, preferred: kind);
    if (plain == null) _log('${kind.name}: frame did not decrypt');
    return plain;
  }

  /// The instant of sensor minute [lifeCount]. The first frame fixes the
  /// sensor's start, so later frames get stable times whenever they arrive.
  DateTime _timeOf(int lifeCount, {required int currentLifeCount}) {
    var pairing = _pairing!;
    if (pairing.sensorStart == null) {
      pairing = pairing.withSensorStart(
        _clock().toUtc().subtract(Duration(minutes: currentLifeCount)),
      );
      _pairing = pairing;
      unawaited(_store.save(pairing));
    }
    return pairing.sensorStart!.add(Duration(minutes: lifeCount));
  }

  void _onPatchStatus(Uint8List frame) {
    final plain = _decrypt(frame, PacketKind.patchStatus);
    if (plain == null) return;
    final PatchStatus status;
    try {
      status = PatchStatus.parse(plain);
    } on FormatException catch (e) {
      return _log(e.message);
    }
    if (status.ended) {
      _ended = true;
      _status.value = SourceStatus.error(
        SourceErrorKind.sensorEnded,
        detail: 'error ${status.errorData}, state ${status.patchState}',
      );
    }
  }

  void _onGlucoseData(Uint8List part) {
    // One reading arrives as two notifications: 15 bytes, then 20. The
    // sizes keep the two halves in step after a lost notification.
    if (part.length == _glucoseHead || part.length == _glucoseFrame) {
      _glucoseParts = BytesBuilder();
    } else if (_glucoseParts.length != _glucoseHead ||
        part.length != _glucoseFrame - _glucoseHead) {
      _glucoseParts = BytesBuilder();
      return _log('glucoseData: stray ${part.length}-byte notification');
    }
    _glucoseParts.add(part);
    if (_glucoseParts.length < _glucoseFrame) return;
    final plain = _decrypt(_glucoseParts.takeBytes(), PacketKind.glucoseData);
    if (plain == null) return;
    final RealtimeGlucose frame;
    try {
      frame = RealtimeGlucose.parse(plain);
    } on FormatException catch (e) {
      return _log(e.message);
    }
    final fresh = <GlucoseReading>[];
    _addHistory(
      frame.historicalLifeCount,
      frame.historical,
      currentLifeCount: frame.lifeCount,
      into: fresh,
    );
    final mgdl = frame.currentMgdl;
    if (mgdl != null &&
        frame.lifeCount >= warmupMinutes &&
        !_minutes.containsKey(frame.lifeCount)) {
      final reading = GlucoseReading(
        time: _timeOf(frame.lifeCount, currentLifeCount: frame.lifeCount),
        mgdl: mgdl,
        source: id,
        kind: ReadingKind.live,
        trend: frame.trend,
      );
      _minutes[frame.lifeCount] = reading;
      fresh.add(reading);
    }
    _emit(fresh);
  }

  void _onHistoricData(Uint8List frame) {
    final plain = _decrypt(frame, PacketKind.historicData);
    if (plain == null) return;
    final HistoricalPage page;
    try {
      page = HistoricalPage.parse(plain);
    } on FormatException catch (e) {
      return _log(e.message);
    }
    // A page cannot fix the sensor's start: it says nothing about now.
    if (_pairing?.sensorStart == null) return _log('history before any live');
    final fresh = <GlucoseReading>[];
    for (var i = 0; i < page.values.length; i++) {
      _addHistory(
        page.lifeCountAt(i),
        page.values[i],
        currentLifeCount: 0,
        into: fresh,
      );
    }
    _emit(fresh);
  }

  void _addHistory(
    int lifeCount,
    PackedGlucose word, {
    required int currentLifeCount,
    required List<GlucoseReading> into,
  }) {
    final mgdl = word.displayMgdl;
    if (mgdl == null ||
        lifeCount < warmupMinutes ||
        _history.containsKey(lifeCount)) {
      return;
    }
    final reading = GlucoseReading(
      time: _timeOf(lifeCount, currentLifeCount: currentLifeCount),
      mgdl: mgdl,
      source: id,
    );
    _history[lifeCount] = reading;
    into.add(reading);
  }

  void _emit(List<GlucoseReading> fresh) {
    if (fresh.isEmpty) return;
    fresh.sort(_byTimeThenKind);
    if (_status.value.state != SourceState.error) {
      _status.value = const SourceStatus.connected();
    }
    _live.add(List.unmodifiable(fresh));
  }

  static int _byTimeThenKind(GlucoseReading a, GlucoseReading b) {
    final byTime = a.time.compareTo(b.time);
    return byTime != 0 ? byTime : a.kind.index.compareTo(b.kind.index);
  }

  /// Returns what the sensor has delivered since the app connected to it.
  /// Older records need a backfill request, which is not built yet.
  @override
  Future<List<GlucoseReading>> fetch(DateTime from, DateTime to) async {
    if (_pairing == null) {
      throw const SourceException(
        SourceErrorKind.unavailable,
        'No sensor is paired',
      );
    }
    final range = TimeRange(from, to);
    return [
      ..._history.values,
      ..._minutes.values,
    ].where((r) => range.contains(r.time)).toList()..sort(_byTimeThenKind);
  }

  @override
  Stream<List<GlucoseReading>> watch() => _live.stream;

  @override
  SourceSetupFlow createSetupFlow() {
    int? receiverId;
    return HandlerSetupFlow(
      initial: const SetupInfo(
        title: 'This takes over your sensor',
        body:
            'A Libre 3 sensor sends readings to one app at a time. After '
            'pairing here, the official app stops receiving readings, so its '
            'alarms and its sharing stop too. Steady has no alarms.',
        isWarning: true,
      ),
      failureTitle: 'Could not connect to the sensor',
      onInput: (current, input, emit) async {
        if (current is SetupInfo ||
            current is SetupFailed &&
                current.kind == SourceErrorKind.authFailed) {
          return _receiverIdStep();
        }
        if (current is SetupFailed) return _scanStep;
        if (current is SetupCredentials) {
          final typed = switch (input) {
            SetupFieldsInput(:final values) =>
              (values[_receiverIdField] ?? '').trim(),
            _ => '',
          };
          receiverId = parseReceiverId(typed);
          if (typed.isNotEmpty && receiverId == null) {
            return _receiverIdStep(
              errorText:
                  'That is not a Receiver ID. It is 0x followed by eight '
                  'letters and digits.',
            );
          }
          if (receiverId == null && !await _canPair()) {
            return const SetupFailed(
              title: 'Connect LibreLinkUp first',
              body:
                  'A sensor only accepts the account it was started with. '
                  'Steady learns that account from LibreLinkUp, so choose '
                  'LibreLinkUp as your glucose source, then come back here. '
                  'Or go back and enter the Receiver ID.',
              kind: SourceErrorKind.authFailed,
            );
          }
          return _scanStep;
        }
        emit(const SetupSearching(title: 'Connecting to the sensor'));
        try {
          final pairing = await _pairer.pair(receiverId: receiverId);
          _log('sensor scanned');
          _nextGeneration();
          _ended = false;
          await _store.save(pairing);
          _history.clear();
          _minutes.clear();
          await _connect(pairing);
        } on SourceException catch (e) {
          _log('setup failed: ${e.kind.name}, ${e.message}');
          _status.value = SourceStatus.error(e.kind, detail: e.message);
          throw SourceException(e.kind, _explain(e));
        }
        return const SetupDone(
          title: 'Sensor connected',
          body: 'The first reading arrives within a minute or two.',
        );
      },
    );
  }

  static const _receiverIdField = 'receiver_id';

  static const _scanStep = SetupScanSensor(
    title: 'Scan your sensor',
    body:
        'Hold the top of your phone against the sensor, and keep it '
        'there until the scan is done.',
  );

  /// Asks for the id the sensor was started with. Steady can work it out for
  /// one of the official apps only.
  SetupCredentials _receiverIdStep({String? errorText}) => SetupCredentials(
    title: 'Which app started your sensor?',
    body:
        'FreeStyle Libre 3: leave this empty. Steady uses your LibreLinkUp '
        'account.\n\n'
        'Libre by Abbott: enter your Receiver ID. An app that has taken over '
        'your sensor before may show it.',
    fields: [
      SetupField(
        key: _receiverIdField,
        label: 'Receiver ID (optional)',
        initialValue: switch (_pairing) {
          final pairing? => formatReceiverId(pairing.receiverId),
          null => null,
        },
        optional: true,
      ),
    ],
    actionLabel: 'Continue',
    errorText: errorText,
  );

  /// What to tell the person; the exact reason is in the log.
  static String _explain(SourceException e) => switch (e.kind) {
    SourceErrorKind.bluetoothOff => 'Turn on Bluetooth, then try again.',
    SourceErrorKind.permissionDenied =>
      'Steady may not use Bluetooth. Allow it in the Settings app, then try '
          'again.',
    SourceErrorKind.sensorNotFound =>
      'No sensor answered. Hold the top of your phone still against it, and '
          'stay close while Steady connects.',
    SourceErrorKind.authFailed =>
      'The sensor did not accept Steady. It may have been started with '
          'another account, or with Libre by Abbott, which needs its '
          'Receiver ID.',
    SourceErrorKind.network =>
      'Steady needs the internet once to set up the connection. Check yours, '
          'then try again.',
    _ => 'Something did not work: ${e.message}.',
  };

  @override
  Future<void> disconnect() async {
    _nextGeneration();
    await _closeLink();
    await _transport.disconnect();
    await _store.clear();
    _pairing = null;
    _ended = false;
    _history.clear();
    _minutes.clear();
    _status.value = const SourceStatus.needsSetup();
  }

  /// Releases the source. It cannot be used afterwards.
  Future<void> dispose() async {
    _nextGeneration();
    _pairing = null;
    unawaited(_lost.cancel());
    await _closeLink();
    await _status.close();
    await _live.close();
  }
}
