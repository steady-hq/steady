import 'package:flutter_test/flutter_test.dart';
import 'package:source_health/source_health.dart';
import 'package:source_health/testing.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';

void main() {
  final t0 = DateTime.utc(2026, 12, 2, 8);
  DateTime at(int minutes) => t0.add(Duration(minutes: minutes));
  GlucoseReading reading(int minute, [double mgdl = 100]) =>
      GlucoseReading(time: at(minute), mgdl: mgdl, source: SourceId.libre3Ble);

  late FakeHealthGateway gateway;
  late HealthGlucoseExportTarget target;

  setUp(() {
    gateway = FakeHealthGateway();
    target = HealthGlucoseExportTarget(gateway: gateway);
  });

  test('is named after the store', () {
    expect(target.name, 'Apple Health');
    gateway.platform = HealthPlatform.healthConnect;
    expect(target.name, 'Health Connect');
  });

  test('asks for the save-glucose sheet only', () async {
    expect(await target.requestAccess(), isTrue);
    expect(gateway.writeAccessRequests, 1);
    expect(gateway.accessRequests, 0);
    gateway.grantWrite = false;
    expect(await target.requestAccess(), isFalse);
  });

  test('says whether the store lets Steady save', () async {
    expect(await target.canWrite(), isNull, reason: 'store does not tell');
    await target.requestAccess();
    expect(await target.canWrite(), isTrue);
    gateway.writeAccess = false;
    expect(await target.canWrite(), isFalse);
  });

  test('others samples leave out what Steady saved', () async {
    gateway.addSeries(start: at(0), count: 3);
    await target.write([reading(15), reading(20)]);
    final others = await target.othersSamples(at(0), at(30));
    expect(others, [at(0), at(5), at(10)]);
  });

  test('others samples are empty when reading is off', () async {
    gateway
      ..addSeries(start: at(0), count: 3)
      ..readDenied = true;
    expect(await target.othersSamples(at(0), at(30)), isEmpty);
  });

  test('saving the same reading again replaces it', () async {
    await target.write([reading(0, 100)]);
    await target.write([reading(0, 101)]);
    expect(gateway.glucose.length, 1);
    expect(gateway.glucose.single.value, 101);
  });

  test('the Health source reads back saved readings as health', () async {
    gateway.addSeries(start: at(0), count: 2);
    await target.write([reading(30), reading(35)]);
    final source = HealthGlucoseSource(
      gateway: gateway,
      clock: () => at(40),
      store: InMemorySecretStore({HealthGlucoseSource.connectedKey: 'true'}),
    );
    await source.restore();
    final got = await source.fetch(at(0), at(40));
    expect(got.map((r) => r.time), [at(0), at(5), at(30), at(35)]);
    expect(got.map((r) => r.source).toSet(), {SourceId.health});
    // Saving still takes them for Steady's own, not another app's.
    expect(await target.othersSamples(at(0), at(40)), [at(0), at(5)]);
  });

  test('save failures reach the caller', () async {
    gateway.writeFailure = const SourceException(
      SourceErrorKind.unavailable,
      'Protected data is unavailable',
    );
    await expectLater(
      target.write([reading(0)]),
      throwsA(isA<SourceException>()),
    );
  });

  test('saving the same readings twice leaves each once', () async {
    await target.write([reading(0), reading(5)]);
    await target.write([reading(0, 140), reading(5)]);
    final steady = gateway.glucose.where((s) => s.sourceId == steadyAppId);
    expect(steady.map((s) => s.time), unorderedEquals([at(0), at(5)]));
    expect(steady.firstWhere((s) => s.time == at(0)).value, 140);
  });
}
