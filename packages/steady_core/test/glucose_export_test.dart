import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:test/test.dart';

final _t0 = DateTime.utc(2026, 12, 2, 8);
DateTime _at(int minutes) => _t0.add(Duration(minutes: minutes));

GlucoseReading _r(
  int minute, {
  double mgdl = 100,
  ReadingKind kind = ReadingKind.history,
  SourceId source = SourceId.libre3Ble,
  int seconds = 0,
}) => GlucoseReading(
  time: _at(minute).add(Duration(seconds: seconds)),
  mgdl: mgdl,
  kind: kind,
  source: source,
);

/// History readings every five minutes from [from] to [to] minutes.
List<GlucoseReading> _every5(int from, int to, {SourceId? source}) => [
  for (var m = from; m <= to; m += 5)
    _r(m, mgdl: 100.0 + m % 40, source: source ?? SourceId.libre3Ble),
];

void main() {
  group('planGlucoseExport', () {
    test('keeps history readings, oldest first', () {
      final plan = planGlucoseExport(readings: [_r(10), _r(0), _r(5)]);
      expect(plan.map((r) => r.time), [_at(0), _at(5), _at(10)]);
    });

    test('leaves out minute values', () {
      final plan = planGlucoseExport(
        readings: [
          _r(0),
          _r(1, kind: ReadingKind.live),
          _r(2, kind: ReadingKind.live),
          _r(5),
        ],
      );
      expect(plan.map((r) => r.time), [_at(0), _at(5)]);
    });

    test('skips readings saved before', () {
      final plan = planGlucoseExport(
        readings: [_r(0), _r(5)],
        saved: {exportKey(_r(0))},
      );
      expect(plan.map((r) => r.time), [_at(5)]);
    });

    test('skips readings another app saved a few seconds apart', () {
      final plan = planGlucoseExport(
        readings: [_r(0), _r(5), _r(10)],
        // The sensor app's clock for the same records.
        others: [_at(0).add(const Duration(seconds: 40)), _at(10)],
      );
      expect(plan.map((r) => r.time), [_at(5)]);
    });

    test('a sample another app saved minutes away does not count', () {
      final plan = planGlucoseExport(
        readings: [_r(0), _r(5)],
        others: [_at(0).add(const Duration(minutes: 3))],
      );
      // 3 minutes after 0 and 2 minutes before 5: within 2.5 of 5 only.
      expect(plan.map((r) => r.time), [_at(0)]);
    });

    test('keeps one of two readings closer than the tolerance', () {
      final plan = planGlucoseExport(
        readings: [_r(0), _r(0, seconds: 30, mgdl: 120), _r(5)],
      );
      expect(plan.map((r) => r.mgdl), [100, 100]);
      expect(plan.map((r) => r.time), [_at(0), _at(5)]);
    });

    test('nothing in, nothing out', () {
      expect(planGlucoseExport(readings: const []), isEmpty);
    });
  });

  group('isExportable', () {
    test('never the health store itself or the sample data', () {
      expect(isExportable(SourceId.health), isFalse);
      expect(isExportable(SourceId.demo), isFalse);
      expect(isExportable(null), isFalse);
      expect(isExportable(SourceId.libre3Ble), isTrue);
      expect(isExportable(SourceId.libreLinkUp), isTrue);
    });
  });

  group('GlucoseExporter', () {
    late FakeGlucoseExportTarget target;
    late InMemoryGlucoseRepository readings;
    late InMemorySettingsStore settings;
    late InMemoryWorkoutImportStore store;
    late FakeClock clock;

    GlucoseExporter exporter({int batch = 200}) => GlucoseExporter(
      target: target,
      readings: readings,
      settings: settings,
      store: store,
      clock: clock.call,
      batch: batch,
    );

    setUp(() {
      target = FakeGlucoseExportTarget();
      readings = InMemoryGlucoseRepository();
      settings = InMemorySettingsStore(
        const AppSettings(activeSource: SourceId.libre3Ble),
      );
      store = InMemoryWorkoutImportStore();
      clock = FakeClock(_at(60));
    });

    test('does nothing while off', () async {
      await readings.upsert(_every5(0, 60));
      final result = await exporter().run();
      expect(result.skipped, isTrue);
      expect(target.saved, isEmpty);
    });

    test('enable asks for access, then saves the last two weeks', () async {
      clock.set(_at(20 * 24 * 60));
      final old = _r(0); // 20 days ago: outside the backfill.
      final recent = _every5(20 * 24 * 60 - 60, 20 * 24 * 60);
      await readings.upsert([old, ...recent]);
      final result = await exporter().enable();
      expect(target.accessRequests, 1);
      expect(result!.saved, recent.length);
      expect(target.saved, recent);
      final state = await store.read();
      expect(state.enabled, isTrue);
      expect(state.lastRun, clock.now);
      expect(state.handled.length, recent.length);
    });

    test('a declined sheet leaves export off', () async {
      target.grant = false;
      expect(await exporter().enable(), isNull);
      expect((await store.read()).enabled, isFalse);
    });

    test('never saves a reading twice across runs', () async {
      await readings.upsert(_every5(0, 30));
      final e = exporter();
      await e.enable();
      expect(target.saved.length, 7);
      clock.advance(const Duration(minutes: 10));
      await readings.upsert(_every5(35, 40));
      final second = await e.run();
      expect(second.saved, 2);
      expect(target.saved.length, 9);
      final third = await e.run();
      expect(third.saved, 0);
      expect(target.saved.length, 9);
    });

    test('readings filled in late, inside the overlap, are saved', () async {
      await readings.upsert([..._every5(0, 10), ..._every5(30, 40)]);
      final e = exporter();
      await e.enable();
      expect(target.saved.length, 6);
      // A sensor that was out of range hands over the gap later.
      await readings.upsert(_every5(15, 25));
      clock.advance(const Duration(hours: 3));
      final result = await e.run();
      expect(result.saved, 3);
      expect(target.saved.map((r) => r.time).toSet().length, 9);
    });

    test('skips what another app already saved', () async {
      await readings.upsert(_every5(0, 20));
      target.others.addAll([
        _at(5).add(const Duration(seconds: 7)),
        _at(10).subtract(const Duration(seconds: 7)),
      ]);
      final result = await exporter().enable();
      expect(result!.saved, 3);
      expect(target.saved.map((r) => r.time), [_at(0), _at(15), _at(20)]);
    });

    test('only the active source is saved, and minute values never', () async {
      await readings.upsert([
        ..._every5(0, 10),
        _r(1, kind: ReadingKind.live),
        _r(2, source: SourceId.libreLinkUp),
        _r(3, source: SourceId.health),
      ]);
      await exporter().enable();
      expect(target.saved.map((r) => r.source).toSet(), {SourceId.libre3Ble});
      expect(target.saved.length, 3);
    });

    test('with Apple Health as the source nothing is copied back', () async {
      await settings.write(const AppSettings(activeSource: SourceId.health));
      await readings.upsert(_every5(0, 30, source: SourceId.health));
      final result = await exporter().enable();
      expect(result!.skipped, isTrue);
      expect(target.saved, isEmpty);
    });

    test(
      'a failed piece keeps the pieces before it and retries the rest',
      () async {
        await readings.upsert(_every5(0, 45)); // 10 readings
        target
          ..writeFailure = const SourceException(SourceErrorKind.unavailable)
          ..failFromWrite = 2;
        final e = exporter(batch: 4);
        final failed = await e.enable();
        expect(failed!.ok, isFalse);
        expect(failed.saved, 8);
        expect(target.saved.length, 8);
        final state = await store.read();
        expect(state.handled.length, 8);
        expect(state.lastRun, isNull);

        target.writeFailure = null;
        final retry = await e.run();
        expect(retry.saved, 2);
        expect(target.saved.map((r) => r.time).toSet().length, 10);
      },
    );

    test('turning it off stops saving and keeps what was saved', () async {
      await readings.upsert(_every5(0, 10));
      final e = exporter();
      await e.enable();
      await e.disable();
      await readings.upsert(_every5(15, 20));
      expect((await e.run()).skipped, isTrue);
      expect(target.saved.length, 3);
      expect((await store.read()).handled.length, 3);
    });

    test('saves nothing while the active source is turned off', () async {
      await readings.upsert(_every5(0, 10));
      final e = exporter();
      await settings.write(
        const AppSettings(
          activeSource: SourceId.libre3Ble,
          activeSourceOn: false,
        ),
      );
      final r = await e.enable();
      expect(r!.skipped, isTrue);
      expect(target.saved, isEmpty);
      await settings.write(const AppSettings(activeSource: SourceId.libre3Ble));
      expect((await e.run()).saved, 3);
    });

    test(
      'never saves health readings, Steady\'s read-back ones included',
      () async {
        await readings.upsert([
          ..._every5(0, 10),
          for (final r in _every5(0, 30)) r.copyWith(source: SourceId.health),
        ]);
        final e = exporter();
        await e.enable();
        expect(target.saved.map((r) => r.source).toSet(), {SourceId.libre3Ble});
        expect(target.saved.length, 3);
      },
    );

    test('forgets saved keys older than the backfill', () async {
      await readings.upsert(_every5(0, 10));
      final e = exporter();
      await e.enable();
      clock.advance(const Duration(days: 15));
      await e.run();
      expect((await store.read()).handled, isEmpty);
    });

    test('start runs after each change to the stored readings', () async {
      final e = exporter();
      await e.enable();
      e.start();
      await readings.upsert(_every5(0, 10));
      await Future<void>.delayed(Duration.zero);
      await e.run();
      expect(target.saved.length, 3);
      await e.stop();
    });

    test('a mock Bluetooth source flows through sync into the store', () async {
      final ble = FakeGlucoseSource(
        id: SourceId.libre3Ble,
        readings: [
          ..._every5(0, 50),
          for (var m = 51; m <= 55; m++) _r(m, kind: ReadingKind.live),
        ],
      );
      final sync = GlucoseSync(
        source: ble,
        repository: readings,
        state: InMemorySyncStateStore(),
        clock: clock.call,
      );
      final e = exporter();
      await e.enable();
      e.start();
      await sync.start();
      ble.emitLive([_r(55), _r(56, kind: ReadingKind.live)]);
      await sync.idle;
      await Future<void>.delayed(Duration.zero);
      await e.run();
      await e.stop();
      await sync.stop();
      expect(target.saved.map((r) => r.time), [
        for (var m = 0; m <= 55; m += 5) _at(m),
      ]);
      expect(target.saved.every((r) => r.kind == ReadingKind.history), isTrue);
    });
  });
}
