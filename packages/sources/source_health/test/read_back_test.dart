import 'package:flutter_test/flutter_test.dart';
import 'package:source_health/source_health.dart';
import 'package:source_health/testing.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';

/// Steady's own saves come back from the health store as health glucose,
/// while saving keeps treating them as Steady's own.
void main() {
  final t0 = DateTime.utc(2026, 12, 2, 8);
  DateTime at(int minutes) => t0.add(Duration(minutes: minutes));
  GlucoseReading primary(int minute, [double mgdl = 100]) => GlucoseReading(
    time: at(minute),
    mgdl: mgdl,
    source: SourceId.libreLinkUp,
  );

  late FakeClock clock;
  late FakeHealthGateway gateway;
  late InMemoryGlucoseRepository readings;
  late InMemorySyncStateStore syncState;

  setUp(() {
    clock = FakeClock(at(60));
    gateway = FakeHealthGateway();
    readings = InMemoryGlucoseRepository();
    syncState = InMemorySyncStateStore();
  });

  Future<HealthGlucoseSource> health() async {
    final s = HealthGlucoseSource(
      gateway: gateway,
      clock: clock.call,
      store: InMemorySecretStore({HealthGlucoseSource.connectedKey: 'true'}),
    );
    await s.restore();
    return s;
  }

  GlucoseExporter exporter(WorkoutImportStore store) => GlucoseExporter(
    target: HealthGlucoseExportTarget(gateway: gateway),
    readings: readings,
    settings: InMemorySettingsStore(
      const AppSettings(activeSource: SourceId.libreLinkUp),
    ),
    store: store,
    clock: clock.call,
  );

  test('read-back readings never outrank the primary and are never saved '
      'again as another app\'s', () async {
    await readings.upsert([for (var m = 0; m < 60; m += 5) primary(m)]);
    final store = InMemoryWorkoutImportStore(WorkoutImportState(enabled: true));
    expect((await exporter(store).run()).saved, 12);

    final sync = GlucoseSync(
      source: await health(),
      repository: readings,
      state: syncState,
      clock: clock.call,
    );
    expect((await sync.syncNow()).fetched, 12);
    final all = await readings.raw(at(0), at(60));
    expect(all.where((r) => r.source == SourceId.health), hasLength(12));
    final shown = await readings.range(at(0), at(60));
    expect(shown.readings.map((r) => r.source).toSet(), {SourceId.libreLinkUp});

    // A new primary reading is saved; the health readings never are.
    await readings.upsert([primary(60)]);
    final again = await exporter(store).run();
    expect(again.saved, 1);
    expect(gateway.glucose, hasLength(13));
  });

  test('after a reinstall, Steady\'s saves fill the gap and a primary '
      'reading at the same time is saved anyway', () async {
    // Saved by an earlier install.
    await HealthGlucoseExportTarget(gateway: gateway)
        .write([for (var m = 0; m < 30; m += 5) primary(m, 120)]);

    final sync = GlucoseSync(
      source: await health(),
      repository: readings,
      state: syncState,
      clock: clock.call,
    );
    await sync.syncNow();
    final refilled = await readings.range(at(0), at(30));
    expect(refilled.length, 6);
    expect(refilled.readings.first.source, SourceId.health);

    // The primary brings the last ten minutes again: it wins on screen
    // and is saved, since the store's sample there is Steady's own.
    await readings.upsert([primary(20, 121), primary(25, 122)]);
    final shown = await readings.range(at(0), at(30));
    expect(shown.readings.map((r) => r.source).toList(), [
      ...List.filled(4, SourceId.health),
      SourceId.libreLinkUp,
      SourceId.libreLinkUp,
    ]);
    final store = InMemoryWorkoutImportStore(WorkoutImportState(enabled: true));
    final r = await exporter(store).run();
    expect(r.saved, 2);
    expect(gateway.glucose, hasLength(6), reason: 'replaced, not added');
  });
}
