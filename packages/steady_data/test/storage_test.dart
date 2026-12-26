import 'dart:io';
import 'dart:math';

import 'package:sqlite3/sqlite3.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_data/steady_data.dart';
import 'package:test/test.dart';

final _t0 = DateTime.utc(2026, 3, 1);
DateTime _at(int minutes) => _t0.add(Duration(minutes: minutes));

/// Three days of mixed data: health history every 5 min, live every minute
/// with a few peaks, and a LibreLinkUp stretch that outranks Health.
List<GlucoseReading> _mixed(int seed) {
  final rnd = Random(seed);
  return [
    for (var m = 0; m < 3 * 24 * 60; m += 5)
      GlucoseReading(
        time: _at(m),
        mgdl: 90 + rnd.nextInt(80).toDouble(),
        source: SourceId.health,
      ),
    for (var m = 0; m < 3 * 24 * 60; m++)
      if (rnd.nextInt(4) == 0)
        GlucoseReading(
          time: _at(m).add(const Duration(seconds: 20)),
          mgdl: 80 + rnd.nextInt(150).toDouble(),
          source: SourceId.health,
          kind: ReadingKind.live,
          trend: Trend.values[rnd.nextInt(Trend.values.length)],
        ),
    for (var m = 1430; m < 1500; m += 5)
      GlucoseReading(time: _at(m + 1), mgdl: 200, source: SourceId.libreLinkUp),
  ];
}

void main() {
  test('waits for another copy of the app that holds the file', () async {
    final dir = Directory.systemTemp.createTempSync('busy');
    addTearDown(() => dir.deleteSync(recursive: true));
    final first = await SteadyStorage.open(dir);
    await first.settings.write(const AppSettings(onboardingComplete: true));
    await first.close();
    // An exclusive lock, as while the log is replayed after a restart.
    final other = sqlite3.open('${dir.path}/${SteadyStorage.fileName}')
      ..execute('PRAGMA locking_mode = EXCLUSIVE')
      ..execute('BEGIN EXCLUSIVE');
    final opening = SteadyStorage.open(dir);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    other
      ..execute('ROLLBACK')
      ..close();
    final storage = await opening;
    addTearDown(storage.close);
    expect((await storage.settings.read()).onboardingComplete, isTrue);
  });

  group('resolution pyramid', () {
    late SteadyStorage storage;
    late InMemoryGlucoseRepository reference;

    setUp(() async {
      storage = await SteadyStorage.inMemory();
      final readings = _mixed(7);
      await storage.glucose.upsert(readings);
      reference = InMemoryGlucoseRepository(readings: readings);
    });
    tearDown(() => storage.close());

    final windows = <(String, DateTime, DateTime)>[
      ('whole days', _at(0), _at(3 * 24 * 60)),
      ('one day', _at(24 * 60), _at(48 * 60)),
      ('ragged edges', _at(37), _at(2 * 24 * 60 + 293)),
      ('inside one day', _at(600), _at(900)),
      ('across midnight', _at(1400), _at(1500)),
      ('past the data', _at(-500), _at(5 * 24 * 60)),
    ];

    for (final (name, from, to) in windows) {
      test('matches resolving everything: $name', () async {
        for (final res in Resolution.values) {
          // Twice: the second read comes from the cached levels.
          for (var pass = 0; pass < 2; pass++) {
            final got = await storage.glucose.range(from, to, resolution: res);
            final want = await reference.range(from, to, resolution: res);
            expect(got.readings, want.readings, reason: '$res pass $pass');
          }
        }
      });
    }

    test(
      'levels are cached per day and dropped when a reading changes',
      () async {
        Future<int> levels() async =>
            (await storage.database
                    .customSelect('SELECT count(*) AS n FROM reading_levels')
                    .getSingle())
                .read<int>('n');

        await storage.glucose.range(
          _at(0),
          _at(3 * 24 * 60),
          resolution: Resolution.oneHour,
        );
        expect(await levels(), 3);

        final spike = GlucoseReading(
          time: _at(24 * 60 + 600),
          mgdl: 333,
          source: SourceId.health,
        );
        await storage.glucose.upsert([spike]);
        await reference.upsert([spike]);
        expect(await levels(), 2, reason: 'only the touched day is dropped');
        final day = await storage.glucose.range(
          _at(0),
          _at(3 * 24 * 60),
          resolution: Resolution.oneHour,
        );
        expect(day.maxMgdl, 333);
        expect(
          day.readings,
          (await reference.range(
            _at(0),
            _at(3 * 24 * 60),
            resolution: Resolution.oneHour,
          )).readings,
        );
      },
    );

    test('pruning drops the readings and the levels of their days', () async {
      Future<List<int>> days() async => [
        for (final r
            in await storage.database
                .customSelect('SELECT day FROM reading_levels ORDER BY day')
                .get())
          r.read<int>('day'),
      ];

      for (final res in [Resolution.oneHour, Resolution.fifteenMinutes]) {
        await storage.glucose.range(_at(0), _at(3 * 24 * 60), resolution: res);
      }
      expect((await days()).length, 6);
      final lastDay = (await days()).last;

      final cutoff = _at(24 * 60 + 90);
      final deleted = await storage.glucose.deleteBefore(cutoff);
      await reference.deleteBefore(cutoff);
      expect(deleted, greaterThan(0));
      expect(await days(), [lastDay, lastDay], reason: 'day 3 untouched');
      for (final res in Resolution.values) {
        final got = await storage.glucose.range(
          _at(0),
          _at(3 * 24 * 60),
          resolution: res,
        );
        final want = await reference.range(
          _at(0),
          _at(3 * 24 * 60),
          resolution: res,
        );
        expect(got.readings, want.readings, reason: '$res');
      }
    });

    test('latest matches the resolved series', () async {
      expect(await storage.glucose.latest(), await reference.latest());
    });
  });

  group('on disk', () {
    late Directory dir;

    setUp(() async => dir = await Directory.systemTemp.createTemp('steady'));
    tearDown(() => dir.delete(recursive: true));

    test('keeps data across a restart, on a background isolate', () async {
      final excluded = <String>[];
      var storage = await SteadyStorage.open(
        dir,
        excludeFromBackup: (d) async => excluded.add(d.path),
      );
      expect(excluded, [dir.path]);
      final meal = MealEntry(
        id: 'm1',
        time: _at(5),
        utcOffset: const Duration(hours: -8),
        title: 'Oatmeal',
      );
      await storage.glucose.upsert(_mixed(1));
      await storage.logs.save(meal);
      await storage.settings.write(
        const AppSettings(
          unit: GlucoseUnit.mmol,
          activeSource: SourceId.health,
        ),
      );
      await storage.syncState.write(
        SyncState(source: SourceId.health, cursor: _at(100), lastError: 'x'),
      );
      await storage.close();

      storage = await SteadyStorage.open(dir);
      expect(await storage.logs.byId('m1'), meal);
      expect((await storage.settings.read()).unit, GlucoseUnit.mmol);
      expect(
        await storage.syncState.read(SourceId.health),
        SyncState(source: SourceId.health, cursor: _at(100), lastError: 'x'),
      );
      expect(await storage.syncState.read(SourceId.demo), isNull);
      expect(
        (await storage.glucose.raw(_at(0), _at(3 * 24 * 60))).length,
        _mixed(1).length,
      );
      await storage.close();
    });

    test('read marks survive a restart and keep their first time', () async {
      var storage = await SteadyStorage.open(dir);
      expect(await storage.reads.read(), isEmpty);
      final seen = <int>[];
      final sub = storage.reads.watch().listen((m) => seen.add(m.length));
      await storage.reads.markRead('what-is-cgm', _at(10));
      await storage.reads.markRead('what-is-cgm', _at(500));
      await storage.reads.markRead('after-meals', _at(20));
      await Future<void>.delayed(Duration.zero);
      expect(seen, [0, 1, 2]);
      await sub.cancel();
      // Settings live in the same table and are left alone.
      await storage.settings.write(const AppSettings(unit: GlucoseUnit.mmol));
      await storage.close();

      storage = await SteadyStorage.open(dir);
      expect(await storage.reads.read(), {
        'what-is-cgm': _at(10),
        'after-meals': _at(20),
      });
      expect((await storage.settings.read()).unit, GlucoseUnit.mmol);
      await storage.close();
    });

    test('the workout import state survives a restart', () async {
      var storage = await SteadyStorage.open(dir);
      final state = WorkoutImportState(
        enabled: true,
        lastRun: _at(90),
        handled: {'w1': _at(0)},
      );
      await storage.workoutImport.write(state);
      final sleep = WorkoutImportState(enabled: true, lastRun: _at(80));
      await storage.sleepImport.write(sleep);
      final steps = WorkoutImportState(enabled: true, lastRun: _at(90));
      await storage.stepsImport.write(steps);
      final export = WorkoutImportState(
        enabled: true,
        lastRun: _at(95),
        handled: {'2026-12-02T08:00:00.000Z': _at(0)},
      );
      await storage.glucoseExport.write(export);
      await storage.reads.markRead('what-is-cgm', _at(10));
      await storage.close();

      storage = await SteadyStorage.open(dir);
      expect(await storage.workoutImport.read(), state);
      // Sleep has its own row: one switch never moves the other.
      expect(await storage.sleepImport.read(), sleep);
      expect(await storage.stepsImport.read(), steps);
      expect(await storage.glucoseExport.read(), export);
      expect((await storage.reads.read()).keys, ['what-is-cgm']);
      await storage.close();
    });

    test('a broken workout import row reads as the defaults', () {
      expect(
        SqlWorkoutImportStore.decode({'enabled': 'yes', 'handled': 3}),
        WorkoutImportState(),
      );
    });

    test('a version 1 database upgrades and keeps its rows', () async {
      final file = File('${dir.path}/${SteadyStorage.fileName}');
      final v1 = sqlite3.open(file.path);
      for (final sql in SteadyDatabase.migrations[0]) {
        v1.execute(sql);
      }
      v1.execute(
        "INSERT INTO readings VALUES ('health', 'history', ?, 123.0, NULL)",
        [_at(0).microsecondsSinceEpoch],
      );
      v1.execute('PRAGMA user_version = 1');
      v1.close();

      final storage = await SteadyStorage.open(dir, background: false);
      expect(await storage.database.tableNames(), contains('reading_levels'));
      final hour = await storage.glucose.range(
        _at(0),
        _at(60),
        resolution: Resolution.oneHour,
      );
      expect(hour.readings.single.mgdl, 123);
      final version = await storage.database
          .customSelect('PRAGMA user_version')
          .getSingle();
      expect(
        version.read<int>('user_version'),
        SteadyDatabase.migrations.length,
      );
      await storage.close();
    });

    test('a new database has the same tables as an upgraded one', () async {
      final fresh = await SteadyStorage.inMemory();
      expect(await fresh.database.tableNames(), [
        'activity_samples',
        'derived_cache',
        'log_entries',
        'reading_levels',
        'readings',
        'settings',
        'sync_state',
      ]);
      await fresh.close();
    });
  });

  test('settings decoding tolerates missing and unknown fields', () {
    expect(SqlSettingsStore.decodeSettings({}), const AppSettings());
    expect(
      SqlSettingsStore.decodeSettings({'unit': 'furlongs', 'extra': 1}),
      const AppSettings(),
    );
    const s = AppSettings(
      unit: GlucoseUnit.mmol,
      targetRange: TargetRange(veryLow: 50, low: 80, high: 170, veryHigh: 280),
      rangePreset: RangePreset.custom,
      activeSource: SourceId.libreLinkUp,
      activeSourceOn: false,
      disclaimerAccepted: true,
      onboardingComplete: true,
      liveActivity: true,
    );
    expect(
      SqlSettingsStore.decodeSettings(SqlSettingsStore.encodeSettings(s)),
      s,
    );
    // Saved before the on/off switch: the source is on.
    expect(
      SqlSettingsStore.decodeSettings({'activeSource': 'librelinkup'}),
      const AppSettings(activeSource: SourceId.libreLinkUp),
    );
  });

  test('settings decoding of the target range', () {
    AppSettings decode(Map<String, Object?> json) =>
        SqlSettingsStore.decodeSettings(json);

    // Saved before presets: low and high only.
    expect(
      decode({'targetLow': 70, 'targetHigh': 180}).rangePreset,
      RangePreset.standard,
    );
    final old = decode({'targetLow': 80, 'targetHigh': 160});
    expect(old.rangePreset, RangePreset.custom);
    expect(old.targetRange, const TargetRange(low: 80, high: 160));

    // A preset's own limits win over stored ones.
    final tight = decode({
      'rangePreset': 'tight',
      'targetLow': 80,
      'targetHigh': 200,
    });
    expect(tight.targetRange, const TargetRange(low: 70, high: 140));

    // Out of order, out of bounds or unknown falls back to standard.
    for (final bad in <Map<String, Object?>>[
      {'rangePreset': 'custom', 'targetLow': 150, 'targetHigh': 140},
      {'rangePreset': 'custom', 'targetHigh': 400},
      {'rangePreset': 'nope', 'targetLow': 80},
    ]) {
      final s = decode(bad);
      expect(s.rangePreset, RangePreset.standard, reason: '$bad');
      expect(s.targetRange, TargetRange.standard, reason: '$bad');
    }
  });

  test(
    'GlucoseSync over SQLite: overlap, idempotence, changed ranges',
    () async {
      final storage = await SteadyStorage.inMemory();
      final clock = FakeClock(_at(3 * 24 * 60));
      final source = FakeGlucoseSource(id: SourceId.health);
      source.add([
        for (final r in _mixed(3))
          if (r.source == SourceId.health) r,
      ]);
      final sync = GlucoseSync(
        source: source,
        repository: storage.glucose,
        state: storage.syncState,
        clock: clock.call,
      );
      final changes = <TimeRange>[];
      final sub = storage.glucose.changes.listen(changes.add);

      expect((await sync.syncNow()).ok, isTrue);
      await pumpEventQueue();
      final afterFirst = changes.length;
      expect(afterFirst, greaterThan(0));

      clock.advance(const Duration(minutes: 30));
      await sync.syncNow();
      await pumpEventQueue();
      expect(changes, hasLength(afterFirst), reason: 'same data, no change');

      final late = GlucoseReading(
        time: _at(3 * 24 * 60 - 45),
        mgdl: 250,
        source: SourceId.health,
      );
      source.add([late]);
      await sync.syncNow();
      await pumpEventQueue();
      expect(changes, hasLength(afterFirst + 1));
      expect(changes.last, TimeRange.covering([late.time]));
      expect(
        (await storage.syncState.read(SourceId.health))!.lastSuccess,
        clock.now,
      );
      await sub.cancel();
      await storage.close();
    },
  );
}
