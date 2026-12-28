import 'dart:async';

import 'package:test/test.dart';

import '../model/activity_sample.dart';
import '../model/glucose_reading.dart';
import '../model/log_entry.dart';
import '../model/resolution.dart';
import '../model/settings.dart';
import '../model/source_id.dart';
import '../model/target_range.dart';
import '../model/time_range.dart';
import '../model/workout.dart';
import '../ports/repositories.dart';
import '../units.dart';

final _t0 = DateTime.utc(2026, 3, 1, 8);
DateTime _at(int minutes) => _t0.add(Duration(minutes: minutes));

GlucoseReading _reading(
  int minute,
  double mgdl, {
  SourceId source = SourceId.health,
  ReadingKind kind = ReadingKind.history,
}) => GlucoseReading(time: _at(minute), mgdl: mgdl, source: source, kind: kind);

/// The behaviour every [GlucoseRepository] must have. [create] returns a
/// new, empty repository.
void glucoseRepositoryContract({
  required String name,
  required FutureOr<GlucoseRepository> Function() create,
  FutureOr<void> Function(GlucoseRepository repository)? dispose,
}) {
  group('GlucoseRepository contract: $name', () {
    late GlucoseRepository repo;

    setUp(() async => repo = await create());
    tearDown(() async => dispose?.call(repo));

    test('is empty at first', () async {
      expect((await repo.range(_at(0), _at(600))).isEmpty, isTrue);
      expect(await repo.latest(), isNull);
      expect(await repo.earliestTime(), isNull);
    });

    test('range is half-open and oldest first', () async {
      await repo.upsert([
        _reading(10, 120),
        _reading(0, 100),
        _reading(5, 110),
      ]);
      final series = await repo.range(_at(0), _at(10));
      expect(series.readings.map((r) => r.mgdl), [100, 110]);
      expect((await repo.latest())!.mgdl, 120);
      expect(await repo.earliestTime(), _at(0));
    });

    test(
      'upsert replaces a reading with the same source, kind and time',
      () async {
        await repo.upsert([_reading(0, 100)]);
        await repo.upsert([_reading(0, 104)]);
        final raw = await repo.raw(_at(0), _at(1));
        expect(raw.single.mgdl, 104);
      },
    );

    test('range resolves history over live and keeps a live peak', () async {
      await repo.upsert([
        for (var m = 0; m <= 10; m++)
          _reading(m, m == 3 ? 190 : 120, kind: ReadingKind.live),
      ]);
      await repo.upsert([
        _reading(0, 118),
        _reading(5, 121),
        _reading(10, 119),
      ]);
      final series = await repo.range(_at(0), _at(11));
      expect(series.maxMgdl, 190, reason: 'the live peak survives backfill');
      expect(series.readings.map((r) => r.time.difference(_t0).inMinutes), [
        0,
        2,
        3,
        5,
        7,
        8,
        10,
      ]);
      expect((await repo.raw(_at(0), _at(11))).length, 14);
    });

    test(
      'range prefers the better source within a five-minute bucket',
      () async {
        await repo.upsert([
          _reading(0, 100, source: SourceId.health),
          _reading(5, 105, source: SourceId.health),
          _reading(1, 140, source: SourceId.libreLinkUp),
        ]);
        final series = await repo.range(_at(0), _at(10));
        expect(series.readings.map((r) => r.mgdl), [140, 105]);
        final healthOnly = await repo.raw(
          _at(0),
          _at(10),
          source: SourceId.health,
        );
        expect(healthOnly.map((r) => r.mgdl), [100, 105]);
      },
    );

    test(
      'coarser resolutions keep the low and the high of each bucket',
      () async {
        await repo.upsert([
          for (var m = 0; m < 60; m++)
            _reading(m, m == 17 ? 210 : (m == 40 ? 62 : 110)),
        ]);
        final hour = await repo.range(
          _at(0),
          _at(60),
          resolution: Resolution.oneHour,
        );
        expect(hour.length, 2);
        expect(hour.maxMgdl, 210);
        expect(hour.minMgdl, 62);
        final full = await repo.range(_at(0), _at(60));
        expect(full.length, 60);
      },
    );

    test('deleteBefore drops older readings of every source', () async {
      const day = Duration(days: 1);
      await repo.upsert([
        for (var h = 0; h < 72; h++)
          GlucoseReading(
            time: _t0.add(Duration(hours: h)),
            mgdl: 100 + h.toDouble(),
            source: h.isEven ? SourceId.health : SourceId.libreLinkUp,
          ),
      ]);
      final from = DateTime.utc(2026, 3, 1), to = from.add(day * 4);
      // Fill any cache of coarser levels first.
      expect(
        (await repo.range(from, to, resolution: Resolution.oneHour)).length,
        72,
      );
      final events = <TimeRange>[];
      final sub = repo.changes.listen(events.add);
      final cutoff = _t0.add(const Duration(hours: 30));

      expect(await repo.deleteBefore(cutoff), 30);
      expect(await repo.earliestTime(), cutoff);
      expect(await repo.raw(from, cutoff), isEmpty);
      expect((await repo.raw(from, to)).length, 42);
      final hourly = await repo.range(from, to, resolution: Resolution.oneHour);
      expect(hourly.length, 42);
      expect(hourly.first!.time.isBefore(cutoff), isFalse);
      expect((await repo.range(from, to)).length, 42);
      await pumpEventQueue();
      expect(events, hasLength(1));
      expect(events.single.contains(_t0), isTrue);

      expect(await repo.deleteBefore(cutoff), 0, reason: 'nothing older');
      await pumpEventQueue();
      expect(events, hasLength(1));
      await sub.cancel();
    });

    test('deleteBefore keeps the sources it is told to', () async {
      await repo.upsert([
        for (var h = 0; h < 48; h++)
          GlucoseReading(
            time: _t0.add(Duration(hours: h)),
            mgdl: 100 + h.toDouble(),
            source: h.isEven ? SourceId.health : SourceId.libreLinkUp,
          ),
      ]);
      final cutoff = _t0.add(const Duration(hours: 30));
      final end = _t0.add(const Duration(hours: 48));
      await repo.range(_t0, end, resolution: Resolution.oneHour);

      expect(await repo.deleteBefore(cutoff, except: {SourceId.health}), 15);
      final old = await repo.raw(_t0, cutoff);
      expect(old, hasLength(15));
      expect(old.every((r) => r.source == SourceId.health), isTrue);
      expect(await repo.raw(cutoff, end), hasLength(18));
      expect(
        (await repo.range(_t0, end, resolution: Resolution.oneHour)).length,
        33,
      );
      expect(await repo.deleteBefore(cutoff, except: {SourceId.health}), 0);
    });

    test('deleteSource drops one source and keeps the others', () async {
      await repo.upsert([
        for (var h = 0; h < 48; h++)
          GlucoseReading(
            time: _t0.add(Duration(hours: h)),
            mgdl: 100 + h.toDouble(),
            source: h.isEven ? SourceId.health : SourceId.libreLinkUp,
          ),
      ]);
      final from = DateTime.utc(2026, 3, 1), to = from.add(Duration(days: 3));
      // Where both have a reading the primary wins, so fill the coarser
      // levels with LibreLinkUp in them first.
      expect(
        (await repo.range(from, to, resolution: Resolution.oneHour)).length,
        48,
      );
      final events = <TimeRange>[];
      final sub = repo.changes.listen(events.add);

      expect(await repo.deleteSource(SourceId.libreLinkUp), 24);
      expect(await repo.raw(from, to, source: SourceId.libreLinkUp), isEmpty);
      expect((await repo.raw(from, to)).length, 24);
      final hourly = await repo.range(from, to, resolution: Resolution.oneHour);
      expect(hourly.length, 24);
      expect(hourly.readings.every((r) => r.source == SourceId.health), isTrue);
      expect((await repo.latest())!.source, SourceId.health);
      await pumpEventQueue();
      expect(events, hasLength(1));
      expect(events.single.contains(_t0.add(Duration(hours: 1))), isTrue);
      expect(events.single.contains(_t0.add(Duration(hours: 47))), isTrue);

      expect(await repo.deleteSource(SourceId.libreLinkUp), 0);
      await pumpEventQueue();
      expect(events, hasLength(1), reason: 'nothing to delete');
      await sub.cancel();
    });

    test(
      'changes reports the span of what changed, and only real changes',
      () async {
        final events = <TimeRange>[];
        final sub = repo.changes.listen(events.add);
        await repo.upsert([_reading(0, 100), _reading(30, 110)]);
        await pumpEventQueue();
        expect(events, hasLength(1));
        expect(events.single.contains(_at(0)), isTrue);
        expect(events.single.contains(_at(30)), isTrue);
        expect(events.single.contains(_at(31)), isFalse);

        await repo.upsert([_reading(0, 100), _reading(30, 110)]);
        await repo.upsert([]);
        await pumpEventQueue();
        expect(events, hasLength(1), reason: 'nothing changed');

        await repo.upsert([_reading(0, 100), _reading(30, 115)]);
        await pumpEventQueue();
        expect(events, hasLength(2));
        expect(events.last.contains(_at(30)), isTrue);
        expect(events.last.contains(_at(0)), isFalse);
        await sub.cancel();
      },
    );
  });
}

MealEntry _meal(String id, int minute, {String title = 'Oatmeal'}) => MealEntry(
  id: id,
  time: _at(minute),
  utcOffset: const Duration(hours: -8),
  title: title,
  tags: const ['breakfast'],
);

/// The behaviour every [LogRepository] must have. [create] returns a new,
/// empty repository.
void logRepositoryContract({
  required String name,
  required FutureOr<LogRepository> Function() create,
  FutureOr<void> Function(LogRepository repository)? dispose,
}) {
  group('LogRepository contract: $name', () {
    late LogRepository repo;

    setUp(() async => repo = await create());
    tearDown(() async => dispose?.call(repo));

    test('saves and returns every kind of entry unchanged', () async {
      final meal = MealEntry(
        id: 'm',
        time: _at(0),
        utcOffset: const Duration(hours: 5, minutes: 30),
        note: 'with berries',
        title: 'Oatmeal',
        photoPath: 'photos/m.jpg',
        tags: const ['breakfast', 'home'],
      );
      final activity = ActivityEntry(
        id: 'a',
        time: _at(30),
        utcOffset: const Duration(hours: -8),
        kind: ActivityKind.walk,
        duration: const Duration(minutes: 25),
        origin: EntryOrigin.health,
      );
      final note = NoteEntry(
        id: 'n',
        time: _at(60),
        utcOffset: Duration.zero,
        note: 'Slept badly',
      );
      await repo.save(meal);
      await repo.save(activity);
      await repo.save(note);
      expect(await repo.byId('m'), meal);
      expect(await repo.byId('a'), activity);
      expect(await repo.byId('n'), note);
      expect(await repo.range(_at(0), _at(61)), [meal, activity, note]);
    });

    test('range is half-open and oldest first', () async {
      await repo.save(_meal('late', 20));
      await repo.save(_meal('early', 0));
      await repo.save(_meal('edge', 30));
      final ids = (await repo.range(_at(0), _at(30))).map((e) => e.id);
      expect(ids, ['early', 'late']);
    });

    test('save with a known id replaces the entry', () async {
      await repo.save(_meal('m', 0));
      await repo.save(_meal('m', 5, title: 'Eggs'));
      final all = await repo.range(_at(0), _at(60));
      expect(all, hasLength(1));
      expect((all.single as MealEntry).title, 'Eggs');
    });

    test('delete removes the entry and ignores unknown ids', () async {
      await repo.save(_meal('m', 0));
      await repo.delete('m');
      await repo.delete('missing');
      expect(await repo.byId('m'), isNull);
      expect(await repo.range(_at(0), _at(60)), isEmpty);
    });

    test(
      'watch emits the current list, then each change in the window',
      () async {
        await repo.save(_meal('a', 0));
        final events = <List<String>>[];
        final sub = repo
            .watch(_at(0), _at(60))
            .listen((list) => events.add([for (final e in list) e.id]));
        await pumpEventQueue();
        expect(events, [
          ['a'],
        ]);
        await repo.save(_meal('b', 10));
        await pumpEventQueue();
        await repo.delete('a');
        await pumpEventQueue();
        expect(events, [
          ['a'],
          ['a', 'b'],
          ['b'],
        ]);
        await sub.cancel();
      },
    );
  });
}

ActivitySample _steps(int minute, double value) => ActivitySample(
  start: _at(minute),
  end: _at(minute + 15),
  kind: ActivitySampleKind.steps,
  value: value,
);

/// The behaviour every [ActivityRepository] must have. [create] returns a
/// new, empty repository.
void activityRepositoryContract({
  required String name,
  required FutureOr<ActivityRepository> Function() create,
  FutureOr<void> Function(ActivityRepository repository)? dispose,
}) {
  group('ActivityRepository contract: $name', () {
    late ActivityRepository repo;

    setUp(() async => repo = await create());
    tearDown(() async => dispose?.call(repo));

    test('range returns samples that overlap the window, by start', () async {
      final sleep = ActivitySample(
        start: _at(-480),
        end: _at(5),
        kind: ActivitySampleKind.sleep,
        value: 485,
      );
      await repo.upsert([_steps(30, 900), _steps(0, 400), sleep]);
      expect(await repo.range(_at(0), _at(30)), [sleep, _steps(0, 400)]);
      expect(
        await repo.range(_at(0), _at(60), kind: ActivitySampleKind.steps),
        [_steps(0, 400), _steps(30, 900)],
      );
      expect(await repo.range(_at(5), _at(10)), [_steps(0, 400)]);
    });

    test('upsert replaces a sample with the same kind and start', () async {
      await repo.upsert([_steps(0, 400)]);
      await repo.upsert([_steps(0, 450)]);
      expect((await repo.range(_at(0), _at(15))).single.value, 450);
    });

    test('changes reports real changes only', () async {
      final events = <TimeRange>[];
      final sub = repo.changes.listen(events.add);
      await repo.upsert([_steps(0, 400)]);
      await repo.upsert([_steps(0, 400)]);
      await pumpEventQueue();
      expect(events, hasLength(1));
      expect(events.single.contains(_at(0)), isTrue);
      await sub.cancel();
    });
  });
}

/// The behaviour every [DerivedCache] must have. [create] returns a new,
/// empty cache.
void derivedCacheContract({
  required String name,
  required FutureOr<DerivedCache> Function() create,
  FutureOr<void> Function(DerivedCache cache)? dispose,
}) {
  group('DerivedCache contract: $name', () {
    late DerivedCache cache;

    setUp(() async => cache = await create());
    tearDown(() async => dispose?.call(cache));

    final day1 = TimeRange(_at(0), _at(24 * 60));
    final day2 = TimeRange(_at(24 * 60), _at(48 * 60));

    test('returns what was put, by kind and key', () async {
      expect(await cache.get(DerivedKinds.daySummary, '2026-03-01'), isNull);
      await cache.put(
        DerivedKinds.daySummary,
        '2026-03-01',
        covers: day1,
        value: {
          'mean': 123.5,
          'bands': [1, 2, 3],
          'note': null,
        },
      );
      await cache.put(
        DerivedKinds.mealResponse,
        '2026-03-01',
        covers: day1,
        value: {'rise': 42},
      );
      expect(await cache.get(DerivedKinds.daySummary, '2026-03-01'), {
        'mean': 123.5,
        'bands': [1, 2, 3],
        'note': null,
      });
      expect(await cache.get(DerivedKinds.mealResponse, '2026-03-01'), {
        'rise': 42,
      });
    });

    test('put replaces the value for the same kind and key', () async {
      await cache.put('k', 'a', covers: day1, value: {'v': 1});
      await cache.put('k', 'a', covers: day1, value: {'v': 2});
      expect(await cache.get('k', 'a'), {'v': 2});
    });

    test('invalidate drops only values that overlap the range', () async {
      await cache.put('k', 'one', covers: day1, value: {'v': 1});
      await cache.put('k', 'two', covers: day2, value: {'v': 2});
      await cache.invalidate(TimeRange(_at(60), _at(120)));
      expect(await cache.get('k', 'one'), isNull);
      expect(await cache.get('k', 'two'), {'v': 2});
      await cache.invalidate(TimeRange(_at(-60), _at(0)));
      expect(await cache.get('k', 'two'), {'v': 2}, reason: 'ranges half-open');
    });

    test('clear drops everything', () async {
      await cache.put('k', 'one', covers: day1, value: {'v': 1});
      await cache.clear();
      expect(await cache.get('k', 'one'), isNull);
    });
  });
}

/// The behaviour every [SettingsStore] must have. [create] returns a store
/// with nothing written yet.
void settingsStoreContract({
  required String name,
  required FutureOr<SettingsStore> Function() create,
  FutureOr<void> Function(SettingsStore store)? dispose,
}) {
  group('SettingsStore contract: $name', () {
    late SettingsStore store;

    setUp(() async => store = await create());
    tearDown(() async => dispose?.call(store));

    const changed = AppSettings(
      unit: GlucoseUnit.mmol,
      targetRange: TargetRange(low: 72, high: 160),
      activeSource: SourceId.health,
      activeSourceOn: false,
      disclaimerAccepted: true,
      onboardingComplete: true,
      liveActivity: true,
      onlineReads: false,
      reportName: 'Jordan Lee',
    );

    test('reads defaults before anything is written', () async {
      expect(await store.read(), const AppSettings());
    });

    test('reads back what was written', () async {
      await store.write(changed);
      expect(await store.read(), changed);
      await store.write(changed.copyWith(activeSource: () => null));
      expect((await store.read()).activeSource, isNull);
    });

    test('watch emits the current settings, then each change', () async {
      final events = <AppSettings>[];
      final sub = store.watch().listen(events.add);
      await pumpEventQueue();
      await store.write(changed);
      await pumpEventQueue();
      expect(events, [const AppSettings(), changed]);
      await sub.cancel();
    });
  });
}

/// The behaviour every [WorkoutImportStore] must have. [create] returns a
/// store with nothing written yet.
void workoutImportStoreContract({
  required String name,
  required FutureOr<WorkoutImportStore> Function() create,
  FutureOr<void> Function(WorkoutImportStore store)? dispose,
}) {
  group('WorkoutImportStore contract: $name', () {
    late WorkoutImportStore store;

    setUp(() async => store = await create());
    tearDown(() async => dispose?.call(store));

    final changed = WorkoutImportState(
      enabled: true,
      lastRun: _at(90),
      handled: {'a': _at(0), 'b': _at(30)},
    );

    test('is off with nothing handled at first', () async {
      expect(await store.read(), WorkoutImportState());
    });

    test('reads back what was written', () async {
      await store.write(changed);
      expect(await store.read(), changed);
      final off = changed.copyWith(enabled: false, handled: const {});
      await store.write(off);
      expect(await store.read(), off);
    });

    test('watch emits the current state, then each change', () async {
      final events = <WorkoutImportState>[];
      final sub = store.watch().listen(events.add);
      await pumpEventQueue();
      await store.write(changed);
      await pumpEventQueue();
      expect(events, [WorkoutImportState(), changed]);
      await sub.cancel();
    });
  });
}
