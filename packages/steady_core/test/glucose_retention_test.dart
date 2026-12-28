import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:test/test.dart';

void main() {
  final start = DateTime.utc(2026, 12, 9, 8);

  GlucoseReading at(DateTime t, SourceId source) =>
      GlucoseReading(time: t, mgdl: 110, source: source);

  test('keeps a year, the constant is named', () {
    expect(glucoseRetention, const Duration(days: 365));
  });

  test('prunes the glucose source older than a year, then once a day, and '
      'keeps all the health store has', () async {
    final clock = FakeClock(start);
    final yearAgo = start.subtract(glucoseRetention);
    final repo = InMemoryGlucoseRepository(
      readings: [
        at(yearAgo.subtract(const Duration(days: 300)), SourceId.health),
        at(yearAgo.subtract(const Duration(days: 3)), SourceId.libreLinkUp),
        at(yearAgo.subtract(const Duration(minutes: 5)), SourceId.libreLinkUp),
        at(yearAgo, SourceId.libreLinkUp),
        at(start.subtract(const Duration(hours: 1)), SourceId.libreLinkUp),
      ],
    );
    final retention = GlucoseRetention(readings: repo, clock: clock.call);

    Future<int> old() async =>
        (await repo.raw(DateTime.utc(2000), start)).length;
    expect(await retention.run(), 2);
    expect(await old(), 3);

    // Not again within the day, even though one more reading aged out.
    clock.advance(const Duration(hours: 23));
    expect(await retention.run(), isNull);
    expect(await old(), 3);

    clock.advance(const Duration(hours: 1));
    expect(await retention.run(), 1);
    expect((await repo.raw(DateTime.utc(2000), start)).map((r) => r.source), [
      SourceId.health,
      SourceId.libreLinkUp,
    ]);
  });

  test('calls while one runs share it', () async {
    final repo = InMemoryGlucoseRepository();
    final retention = GlucoseRetention(
      readings: repo,
      clock: FakeClock(start).call,
    );
    final a = retention.run(), b = retention.run();
    expect(await a, 0);
    expect(await b, 0);
    expect(await retention.run(), isNull);
  });
}
