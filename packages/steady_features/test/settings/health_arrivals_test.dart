import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_features/steady_features.dart';
import 'package:test/test.dart';

// Local times: "today" is the phone's day in any time zone.
final _now = DateTime(2026, 12, 9, 14, 30);

ActivitySample _sleep(DateTime start, Duration length) => ActivitySample(
  start: start,
  end: start.add(length),
  kind: ActivitySampleKind.sleep,
  value: length.inMinutes.toDouble(),
);

ActivitySample _steps(DateTime start, double n) => ActivitySample(
  start: start,
  end: start.add(const Duration(hours: 1)),
  kind: ActivitySampleKind.steps,
  value: n,
);

ActivityEntry _workout(
  String id,
  DateTime time, {
  EntryOrigin origin = EntryOrigin.health,
}) => ActivityEntry(
  id: id,
  time: time,
  utcOffset: time.timeZoneOffset,
  kind: ActivityKind.run,
  duration: const Duration(minutes: 30),
  origin: origin,
);

GlucoseReading _g(DateTime t, SourceId source) =>
    GlucoseReading(time: t, mgdl: 110, source: source);

Future<void> _flush() => Future<void>.delayed(Duration.zero);

void main() {
  group('summarizeHealthArrivals', () {
    test('nothing arrived: every row is none', () {
      final a = summarizeHealthArrivals(now: _now);
      expect(a.loaded, isTrue);
      expect(a.newestGlucose, isNull);
      expect(a.lastSleep, isNull);
      expect(a.lastWorkout, isNull);
      expect(a.stepsToday, isNull);
      expect(a.anyMissing, isTrue);
      expect(a.olderFromHealth, isFalse);
    });

    test('picks the latest night, the latest imported workout and today\'s '
        'steps', () {
      final lastNight = DateTime(2026, 12, 8, 23);
      final a = summarizeHealthArrivals(
        now: _now,
        newestGlucose: _now.subtract(const Duration(minutes: 14)),
        sleep: [
          _sleep(DateTime(2026, 12, 7, 23), const Duration(hours: 7)),
          _sleep(lastNight, const Duration(hours: 3)),
          _sleep(
            lastNight.add(const Duration(hours: 3, minutes: 20)),
            const Duration(hours: 4, minutes: 10),
          ),
        ],
        log: [
          _workout('a', DateTime(2026, 12, 6, 18)),
          _workout('b', DateTime(2026, 12, 8, 7)),
          _workout(
            'typed',
            DateTime(2026, 12, 9, 8),
            origin: EntryOrigin.manual,
          ),
        ],
        steps: [
          _steps(DateTime(2026, 12, 8, 22), 900), // yesterday
          _steps(DateTime(2026, 12, 9, 8), 3000),
          _steps(DateTime(2026, 12, 9, 12), 1210),
        ],
      );
      expect(a.newestGlucose, _now.subtract(const Duration(minutes: 14)));
      expect(a.lastSleep!.start, lastNight.toUtc());
      expect(a.lastSleep!.asleep, const Duration(hours: 7, minutes: 10));
      expect(a.lastWorkout!.id, 'b');
      expect(a.stepsToday, 4210);
      expect(a.anyMissing, isFalse);
    });

    test('steps from yesterday only are none today', () {
      final a = summarizeHealthArrivals(
        now: _now,
        steps: [_steps(DateTime(2026, 12, 8, 22), 900)],
      );
      expect(a.stepsToday, isNull);
    });
  });

  group('HealthArrivalsCubit', () {
    late InMemoryGlucoseRepository readings;
    late InMemoryActivityRepository activity;
    late InMemoryLogRepository logs;
    late InMemorySettingsStore settings;

    HealthArrivalsCubit cubit() => HealthArrivalsCubit(
      readings: readings,
      activity: activity,
      logs: logs,
      settings: settings,
      clock: () => _now,
    );

    setUp(() {
      readings = InMemoryGlucoseRepository();
      activity = InMemoryActivityRepository();
      logs = InMemoryLogRepository();
      settings = InMemorySettingsStore(
        const AppSettings(activeSource: SourceId.libreLinkUp),
      );
    });

    test('reads the stores and follows new readings and activity', () async {
      final c = cubit();
      await _flush();
      expect(c.state.loaded, isTrue);
      expect(c.state.newestGlucose, isNull);

      final older = _now.subtract(const Duration(days: 40));
      await readings.upsert([
        _g(older, SourceId.health),
        _g(_now.subtract(const Duration(minutes: 3)), SourceId.libreLinkUp),
      ]);
      await _flush();
      await c.refresh();
      expect(c.state.newestGlucose, older.toUtc(), reason: 'health only');
      expect(c.state.olderFromHealth, isTrue);

      await activity.upsert([_steps(DateTime(2026, 12, 9, 9), 4210)]);
      await _flush();
      await c.refresh();
      expect(c.state.stepsToday, 4210);

      await logs.save(_workout('w', DateTime(2026, 12, 8, 7)));
      await c.refresh();
      expect(c.state.lastWorkout?.id, 'w');
      await c.close();
    });

    test(
      'no older history from Apple Health when the primary came first',
      () async {
        await readings.upsert([
          _g(_now.subtract(const Duration(days: 3)), SourceId.libreLinkUp),
          _g(_now.subtract(const Duration(days: 1)), SourceId.health),
        ]);
        final c = cubit();
        await c.refresh();
        expect(c.state.olderFromHealth, isFalse);
        await c.close();
      },
    );

    test('with no primary, Apple Health is not "older"', () async {
      await settings.write(const AppSettings(activeSource: SourceId.health));
      await readings.upsert([
        _g(_now.subtract(const Duration(days: 3)), SourceId.health),
      ]);
      final c = cubit();
      await c.refresh();
      expect(c.state.olderFromHealth, isFalse);
      expect(c.state.newestGlucose, isNotNull);
      await c.close();
    });
  });
}
