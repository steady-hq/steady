import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nfc_manager/nfc_manager.dart';
import 'package:nfc_manager/nfc_manager_ios.dart';
import 'package:sensor_radio/src/nfc_manager_reader.dart';
import 'package:source_libre3_ble/source_libre3_ble.dart';
import 'package:steady_core/steady_core.dart';

final class FakeManager implements NfcManager {
  NfcAvailability availability = NfcAvailability.enabled;

  /// What happens once the session runs.
  void Function(FakeManager m)? then;
  late void Function(NfcTag) discover;
  void Function(NfcReaderSessionErrorIos)? sessionError;
  final calls = <String>[];

  @override
  Future<NfcAvailability> checkAvailability() async => availability;

  @override
  Future<void> startSession({
    required Set<NfcPollingOption> pollingOptions,
    required void Function(NfcTag tag) onDiscovered,
    String? alertMessageIos,
    bool invalidateAfterFirstReadIos = true,
    void Function(NfcReaderSessionErrorIos)? onSessionErrorIos,
    bool noPlatformSoundsAndroid = false,
  }) async {
    calls.add('start ${pollingOptions.single.name}: $alertMessageIos');
    discover = onDiscovered;
    sessionError = onSessionErrorIos;
    then?.call(this);
  }

  @override
  Future<void> stopSession({
    String? alertMessageIos,
    String? errorMessageIos,
  }) async => calls.add(errorMessageIos == null ? 'stop' : 'stop failed');

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class FakeTag implements Libre3NfcTag {
  @override
  Future<Uint8List> command(
    int code, [
    List<int> parameters = const [],
  ]) async => Uint8List.fromList([0, code]);
}

Matcher _fails(SourceErrorKind kind) =>
    throwsA(isA<SourceException>().having((e) => e.kind, 'kind', kind));

void main() {
  const tag = NfcTag(data: 'tag');
  late FakeManager manager;
  setUp(() => manager = FakeManager());

  NfcManagerReader reader({
    Libre3NfcTag? sensor,
    Duration timeout = const Duration(seconds: 5),
  }) => NfcManagerReader(
    prompt: 'Hold near the sensor',
    manager: manager,
    open: (_) => sensor,
    scanTimeout: timeout,
  );

  test('runs the commands against the sensor and ends the scan', () async {
    manager.then = (m) => m.discover(tag);
    final answer = await reader(sensor: FakeTag()).scan((t) => t.command(0xa1));
    expect(answer, [0, 0xa1]);
    expect(manager.calls, ['start iso15693: Hold near the sensor', 'stop']);
  });

  test('another kind of tag is refused', () async {
    manager.then = (m) => m.discover(tag);
    await expectLater(
      reader().scan((t) async => 1),
      _fails(SourceErrorKind.sensorNotFound),
    );
    expect(manager.calls.last, 'stop failed');
  });

  test('a cancelled scan ends the wait', () async {
    manager.then = (m) => m.sessionError!(
      const NfcReaderSessionErrorIos(
        code: NfcReaderErrorCodeIos.readerSessionInvalidationErrorUserCanceled,
        message: 'cancelled',
      ),
    );
    await expectLater(
      reader().scan((t) async => 1),
      _fails(SourceErrorKind.sensorNotFound),
    );
  });

  test('gives up when nothing is scanned', () async {
    await expectLater(
      reader(timeout: const Duration(milliseconds: 10)).scan((t) async => 1),
      _fails(SourceErrorKind.sensorNotFound),
    );
    expect(manager.calls.last, 'stop failed');
  });

  test('no scan starts without NFC', () async {
    for (final a in [NfcAvailability.disabled, NfcAvailability.unsupported]) {
      manager.availability = a;
      await expectLater(
        reader().scan((t) async => 1),
        _fails(SourceErrorKind.unavailable),
      );
    }
    expect(manager.calls, isEmpty);
  });

  test('an error of the sensor passes through', () async {
    manager.then = (m) => m.discover(tag);
    await expectLater(
      reader(sensor: FakeTag()).scan<void>(
        (t) async => throw const SourceException(SourceErrorKind.authFailed),
      ),
      _fails(SourceErrorKind.authFailed),
    );
    expect(manager.calls.last, 'stop failed');
  });

  group('iPhone', () {
    test('puts the flags byte back in front', () async {
      late List<int> sent;
      final t = IosLibre3Tag((code, parameters) async {
        sent = [code, ...parameters];
        return Uint8List.fromList([0xa5, 1]);
      });
      expect(await t.command(0xa8, [9, 8]), [0, 0xa5, 1]);
      expect(sent, [0xa8, 9, 8]);
    });

    test('turns a refusal into its error code', () async {
      final t = IosLibre3Tag(
        (_, _) => throw PlatformException(
          code:
              'Error Domain=NFCError Code=102 "Tag response error / no '
              'response" UserInfo={ISO15693TagResponseErrorCode=177, '
              'NSLocalizedDescription=Tag response error / no response}',
        ),
      );
      expect(await t.command(0xa8), [1, libre3NfcReceiverMismatch]);
    });

    test('a lost sensor is an error, not a refusal', () async {
      final t = IosLibre3Tag(
        (_, _) => throw PlatformException(
          code: 'Error Domain=NFCError Code=100 "Tag connection lost"',
        ),
      );
      await expectLater(
        t.command(0xa1),
        _fails(SourceErrorKind.sensorNotFound),
      );
    });
  });

  test('Android sends whole frames and returns them as they are', () async {
    late List<int> sent;
    final t = AndroidLibre3Tag((frame) async {
      sent = frame;
      return Uint8List.fromList([1, 0xb1]);
    });
    expect(await t.command(0xa8, [9]), [1, 0xb1]);
    expect(sent, [0x02, 0xa8, 0x7a, 9]);
  });
}
